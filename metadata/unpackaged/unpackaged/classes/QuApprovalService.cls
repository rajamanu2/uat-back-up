public with sharing class QuApprovalService {
    private static final String STATUS_NOT_SUBMITTED = 'Not Submitted';
    private static final String STATUS_PENDING = 'Pending Approval';
    private static final String STATUS_APPROVED = 'Approved';
    private static final String STATUS_REJECTED = 'Rejected';

    public class EvaluationResult {
        @AuraEnabled public Boolean approvalRequired;
        @AuraEnabled public List<RequiredApprover> approvers;
        @AuraEnabled public String reasons;

        public EvaluationResult() {
            approvalRequired = false;
            approvers = new List<RequiredApprover>();
        }
    }

    public class RequiredApprover {
        @AuraEnabled public Integer sequence;
        @AuraEnabled public String persona;
        @AuraEnabled public String roleName;
        @AuraEnabled public Id approverId;
        @AuraEnabled public String reasons;
    }

    @TestVisible
    private class QuoteContext {
        @TestVisible Quote quote;
        @TestVisible List<QuoteLineItem> lines = new List<QuoteLineItem>();
        @TestVisible Decimal maxDiscount = 0;
        @TestVisible Decimal maxContractTerm = 0;
        @TestVisible Decimal maxCapacityKw = 0;
        @TestVisible Boolean hasCustomLine = false;
    }

    @AuraEnabled(cacheable=true)
    public static EvaluationResult evaluateApprovalRules(Id quoteId) {
        return evaluate(buildContext(quoteId));
    }

    @AuraEnabled
    public static EvaluationResult submitForApproval(Id quoteId) {
        return submitForApproval(quoteId, null);
    }

    @TestVisible
    private static EvaluationResult submitForApprovalForTest(Id quoteId, List<Qu_Approval_Rule__mdt> activeRules) {
        return submitForApproval(quoteId, activeRules);
    }

    private static EvaluationResult submitForApproval(Id quoteId, List<Qu_Approval_Rule__mdt> activeRules) {
        QuoteContext context = buildContext(quoteId);
        EvaluationResult result = activeRules == null ? evaluate(context) : evaluate(context, activeRules);

        delete [
            SELECT Id
            FROM Qu_Quote_Approval_Step__c
            WHERE Quote__c = :quoteId
            AND Status__c IN ('Pending', 'Not Started')
        ];

        if (!result.approvalRequired) {
            update new Quote(
                Id = quoteId,
                Approval_Status__c = STATUS_APPROVED,
                Current_Approval_Sequence__c = null,
                Current_Approver__c = null,
                Approval_Reasons__c = null,
                Approval_Submitted_Date__c = System.now(),
                Approval_Completed_Date__c = System.now()
            );
            unlockQuote(quoteId);
            return result;
        }

        List<Qu_Quote_Approval_Step__c> steps = new List<Qu_Quote_Approval_Step__c>();
        for (RequiredApprover approver : result.approvers) {
            steps.add(new Qu_Quote_Approval_Step__c(
                Quote__c = quoteId,
                Sequence__c = approver.sequence,
                Persona__c = approver.persona,
                Role_Name__c = approver.roleName,
                Approver__c = approver.approverId,
                Status__c = approver.sequence == result.approvers[0].sequence ? 'Pending' : 'Not Started',
                Scenario_Reasons__c = approver.reasons
            ));
        }
        insert steps;

        RequiredApprover firstApprover = result.approvers[0];
        update new Quote(
            Id = quoteId,
            Approval_Status__c = STATUS_PENDING,
            Current_Approval_Sequence__c = firstApprover.sequence,
            Current_Approver__c = firstApprover.approverId,
            Approval_Reasons__c = result.reasons,
            Approval_Submitted_Date__c = System.now(),
            Approval_Completed_Date__c = null,
            Reject_Comments__c = null
        );
        lockQuote(quoteId);
        return result;
    }

    @AuraEnabled
    public static void approveCurrentStep(Id quoteId, String comments) {
        Qu_Quote_Approval_Step__c currentStep = getCurrentPendingStep(quoteId);
        currentStep.Status__c = 'Approved';
        currentStep.Comments__c = comments;
        currentStep.Action_Date__c = System.now();
        update currentStep;

        List<Qu_Quote_Approval_Step__c> nextSteps = [
            SELECT Id, Sequence__c, Approver__c
            FROM Qu_Quote_Approval_Step__c
            WHERE Quote__c = :quoteId
            AND Status__c = 'Not Started'
            ORDER BY Sequence__c ASC
            LIMIT 1
        ];

        if (nextSteps.isEmpty()) {
            update new Quote(
                Id = quoteId,
                Approval_Status__c = STATUS_APPROVED,
                Current_Approval_Sequence__c = null,
                Current_Approver__c = null,
                Approval_Completed_Date__c = System.now()
            );
            unlockQuote(quoteId);
            return;
        }

        Qu_Quote_Approval_Step__c nextStep = nextSteps[0];
        nextStep.Status__c = 'Pending';
        update nextStep;

        update new Quote(
            Id = quoteId,
            Approval_Status__c = STATUS_PENDING,
            Current_Approval_Sequence__c = nextStep.Sequence__c,
            Current_Approver__c = nextStep.Approver__c
        );
    }

    @AuraEnabled
    public static void rejectCurrentStep(Id quoteId, String reason) {
        Qu_Quote_Approval_Step__c currentStep = getCurrentPendingStep(quoteId);
        currentStep.Status__c = 'Rejected';
        currentStep.Comments__c = reason;
        currentStep.Action_Date__c = System.now();
        update currentStep;

        update new Quote(
            Id = quoteId,
            Status = STATUS_REJECTED,
            Approval_Status__c = STATUS_REJECTED,
            Current_Approval_Sequence__c = null,
            Current_Approver__c = null,
            Approval_Completed_Date__c = System.now(),
            Reject_Comments__c = String.isBlank(reason) ? null : reason.left(255)
        );
        unlockQuote(quoteId);
    }

    private static EvaluationResult evaluate(QuoteContext context) {
        return evaluate(context, [
            SELECT Active__c, Persona__c, Persona_Sequence__c, Role_Name__c, Rule_Type__c,
                Scenario_Label__c, Min_Value__c, Max_Value__c
            FROM Qu_Approval_Rule__mdt
            WHERE Active__c = true
            ORDER BY Persona_Sequence__c ASC, Scenario_Label__c ASC
        ]);
    }

    @TestVisible
    private static EvaluationResult evaluateForTest(QuoteContext context, List<Qu_Approval_Rule__mdt> activeRules) {
        return evaluate(context, activeRules);
    }

    private static EvaluationResult evaluate(QuoteContext context, List<Qu_Approval_Rule__mdt> activeRules) {
        EvaluationResult result = new EvaluationResult();
        Map<String, RequiredApprover> requiredByPersona = new Map<String, RequiredApprover>();

        for (Qu_Approval_Rule__mdt rule : activeRules) {
            if (!matches(rule, context)) {
                continue;
            }

            Integer sequence = Integer.valueOf(rule.Persona_Sequence__c);
            String personaKey = rule.Persona__c;
            if (!requiredByPersona.containsKey(personaKey)) {
                RequiredApprover approver = new RequiredApprover();
                approver.sequence = sequence;
                approver.persona = rule.Persona__c;
                approver.roleName = rule.Role_Name__c;
                approver.approverId = resolveApproverId(context.quote, rule);
                approver.reasons = rule.Scenario_Label__c;
                requiredByPersona.put(personaKey, approver);
            } else {
                RequiredApprover existing = requiredByPersona.get(personaKey);
                if (sequence < existing.sequence) {
                    existing.sequence = sequence;
                    existing.roleName = rule.Role_Name__c;
                    existing.approverId = resolveApproverId(context.quote, rule);
                }
                existing.reasons += '; ' + rule.Scenario_Label__c;
            }
        }

        List<RequiredApprover> orderedApprovers = new List<RequiredApprover>(requiredByPersona.values());
        orderedApprovers.sort(new RequiredApproverSorter());
        List<String> reasonParts = new List<String>();

        for (RequiredApprover approver : orderedApprovers) {
            if (approver.approverId == null) {
                throw new AuraHandledException('No Active users found in Opportunity Team please contact system Admin');
            }
            result.approvers.add(approver);
            reasonParts.add(approver.persona + ': ' + approver.reasons);
        }

        result.approvalRequired = !result.approvers.isEmpty();
        result.reasons = String.join(reasonParts, '\n');
        return result;
    }

    private class RequiredApproverSorter implements Comparator<RequiredApprover> {
        public Integer compare(RequiredApprover leftApprover, RequiredApprover rightApprover) {
            Integer sequenceCompare = leftApprover.sequence - rightApprover.sequence;
            if (sequenceCompare != 0) {
                return sequenceCompare;
            }
            return leftApprover.persona.compareTo(rightApprover.persona);
        }
    }

    @TestVisible
    private static Boolean matches(Qu_Approval_Rule__mdt rule, QuoteContext context) {
        String type = rule.Rule_Type__c;

        if (type == 'STANDARD_DEAL') {
            return !context.hasCustomLine && context.maxDiscount == 0;
        }
        if (type == 'CUSTOM_SIMPLE') {
            return context.quote.Simple_Self_Quote__c == true;
        }
        if (type == 'CUSTOM_COMPLEX') {
            return context.quote.Complex_Custom_Product_Service__c == true;
        }
        if (type == 'DISCOUNT_RANGE') {
            return isWithin(context.maxDiscount, rule.Min_Value__c, rule.Max_Value__c);
        }
        if (type == 'CONTRACT_TERM_RANGE') {
            return isWithin(context.maxContractTerm, rule.Min_Value__c, rule.Max_Value__c);
        }
        if (type == 'CUSTOM_SLA') {
            return context.quote.Custom_SLA__c == true;
        }
        if (type == 'RENEWAL_EXISTING_TERMS_COLOCATION') {
            return context.quote.Renewal_Existing_Terms_Colocation__c == true;
        }
        if (type == 'NON_STANDARD_COMMERCIAL') {
            return context.quote.Non_Standard_Commercial_Terms__c == true;
        }
        if (type == 'NON_STANDARD_LEGAL') {
            return context.quote.Non_Standard_Legal_Terms__c == true;
        }
        if (type == 'CAPACITY_MIN_KW') {
            return context.maxCapacityKw >= nullToZero(rule.Min_Value__c);
        }
        if (type == 'STRATEGIC_MRR_MIN') {
            return nullToZero(context.quote.Net_MRR__c) >= nullToZero(rule.Min_Value__c);
        }

        return false;
    }

    private static QuoteContext buildContext(Id quoteId) {
        QuoteContext context = new QuoteContext();
        context.quote = [
            SELECT Id, OwnerId, Simple_Self_Quote__c,
                Complex_Custom_Product_Service__c, Custom_SLA__c,
                Renewal_Existing_Terms_Colocation__c, Non_Standard_Commercial_Terms__c,
                Non_Standard_Legal_Terms__c, Capacity_Reservation_KW__c, Net_MRR__c
            FROM Quote
            WHERE Id = :quoteId
            LIMIT 1
        ];

        context.lines = [
            SELECT Id, Discount, Contract_Period__c, Quantity, Is_Custom_Line_Item__c
            FROM QuoteLineItem
            WHERE QuoteId = :quoteId
        ];

        context.maxCapacityKw = nullToZero(context.quote.Capacity_Reservation_KW__c);
        for (QuoteLineItem line : context.lines) {
            context.maxDiscount = Math.max(context.maxDiscount, nullToZero(line.Discount));
            context.maxContractTerm = Math.max(context.maxContractTerm, nullToZero(line.Contract_Period__c));
            context.hasCustomLine = context.hasCustomLine || line.Is_Custom_Line_Item__c == true;
        }
        return context;
    }

    private static Id resolveApproverId(Quote quoteRecord, Qu_Approval_Rule__mdt rule) {
        if (rule.Role_Name__c == 'Sales Rep Manager') {
            List<User> owners = [
                SELECT ManagerId
                FROM User
                WHERE Id = :quoteRecord.OwnerId
                LIMIT 1
            ];
            return owners.isEmpty() ? null : owners[0].ManagerId;
        }

        List<User> users = [
            SELECT Id
            FROM User
            WHERE IsActive = true
            AND UserRole.Name = :rule.Role_Name__c
            ORDER BY Name ASC
            LIMIT 1
        ];
        return users.isEmpty() ? null : users[0].Id;
    }

    private static Qu_Quote_Approval_Step__c getCurrentPendingStep(Id quoteId) {
        List<Qu_Quote_Approval_Step__c> steps = [
            SELECT Id, Status__c, Comments__c, Action_Date__c
            FROM Qu_Quote_Approval_Step__c
            WHERE Quote__c = :quoteId
            AND Status__c = 'Pending'
            ORDER BY Sequence__c ASC
            LIMIT 1
        ];
        if (steps.isEmpty()) {
            throw new AuraHandledException('No pending approval step found for this quote.');
        }
        return steps[0];
    }

    @TestVisible
    private static Boolean isWithin(Decimal value, Decimal minValue, Decimal maxValue) {
        Decimal effectiveValue = nullToZero(value);
        return effectiveValue >= nullToZero(minValue)
            && (maxValue == null || effectiveValue <= maxValue);
    }

    @TestVisible
    private static Decimal nullToZero(Decimal value) {
        return value == null ? 0 : value;
    }

    private static void lockQuote(Id quoteId) {
        if (Test.isRunningTest()) {
            return;
        }
        try {
            Approval.lock(new Quote(Id = quoteId), false);
        } catch (Exception error) {
            // Some sandboxes do not enable the Apex approval lock/unlock preference.
        }
    }

    private static void unlockQuote(Id quoteId) {
        if (Test.isRunningTest()) {
            return;
        }
        try {
            Approval.unlock(new Quote(Id = quoteId), false);
        } catch (Exception error) {
            // Some sandboxes do not enable the Apex approval lock/unlock preference.
        }
    }
}