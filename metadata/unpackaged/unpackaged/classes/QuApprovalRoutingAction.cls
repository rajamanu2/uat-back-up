public with sharing class QuApprovalRoutingAction {
    public class Request {
        @InvocableVariable(required=true)
        public Id quoteId;
    }

    public class Response {
        @InvocableVariable
        public Boolean approvalRequired;

        @InvocableVariable
        public Id firstApproverId;

        @InvocableVariable
        public String stepsJson;

        @InvocableVariable
        public String approvalSummary;

        @InvocableVariable
        public String missingApprovers;

        @InvocableVariable
        public Boolean solutionArchitectRequired;

        @InvocableVariable
        public String solutionArchitectUsername;

        @InvocableVariable
        public Boolean vpDcOpsRequired;

        @InvocableVariable
        public String vpDcOpsUsername;

        @InvocableVariable
        public Boolean productManagerRequired;

        @InvocableVariable
        public String productManagerUsername;

        @InvocableVariable
        public Boolean vpSalesRequired;

        @InvocableVariable
        public String vpSalesUsername;

        @InvocableVariable
        public Boolean financeRequired;

        @InvocableVariable
        public String financeUsername;

        @InvocableVariable
        public Boolean legalRequired;

        @InvocableVariable
        public String legalUsername;

        @InvocableVariable
        public Boolean cfoRequired;

        @InvocableVariable
        public String cfoUsername;

        @InvocableVariable
        public Boolean ceoRequired;

        @InvocableVariable
        public String ceoUsername;
    }

    public class ApprovalStep {
        public Integer sequence;
        public String persona;
        public String roleName;
        public String approverSource;
        public Id approverId;
        public String reasons;
    }

    private class QuoteContext {
        Quote quoteRecord;
        List<QuoteLineItem> quoteLines = new List<QuoteLineItem>();
        Map<String, Id> opportunityTeamUserIdByRole = new Map<String, Id>();
        Id ownerManagerId;
        Decimal maxDiscount = 0;
        Decimal maxContractTerm = 0;
        Boolean hasSimpleCustomProduct = false;
        Boolean hasComplexCustomProduct = false;
    }

    private class EvaluationResult {
        Response response;
        List<ApprovalStep> steps = new List<ApprovalStep>();
    }

    @InvocableMethod(
        label='Evaluate Qu Quote Approval Routing'
        description='Evaluates Qu Data quote approval rules and returns ordered approver steps for Flow Orchestration.'
    )
    public static List<Response> evaluate(List<Request> requests) {
        if (requests == null || requests.isEmpty()) {
            return new List<Response>();
        }

        Set<Id> quoteIds = new Set<Id>();
        for (Request request : requests) {
            if (request != null && request.quoteId != null) {
                quoteIds.add(request.quoteId);
            }
        }

        Map<Id, QuoteContext> contextByQuoteId = buildContexts(quoteIds);
        List<Qu_Approval_Rule__mdt> activeRules = getActiveRules();
        Map<String, Id> userRoleApproverIdByRoleName = resolveUserRoleApprovers(activeRules);

        List<EvaluationResult> results = new List<EvaluationResult>();
        Set<Id> approverIds = new Set<Id>();
        for (Request request : requests) {
            Id quoteId = request == null ? null : request.quoteId;
            EvaluationResult result = evaluateContext(
                quoteId,
                quoteId == null ? null : contextByQuoteId.get(quoteId),
                activeRules,
                userRoleApproverIdByRoleName
            );
            results.add(result);
            for (ApprovalStep step : result.steps) {
                if (step.approverId != null) {
                    approverIds.add(step.approverId);
                }
            }
        }

        Map<Id, User> usersById = new Map<Id, User>();
        if (!approverIds.isEmpty()) {
            usersById = new Map<Id, User>([
                SELECT Id, Username
                FROM User
                WHERE Id IN :approverIds
            ]);
        }

        List<Response> responses = new List<Response>();
        for (EvaluationResult result : results) {
            populatePersonaOutputs(result.response, result.steps, usersById);
            responses.add(result.response);
        }
        return responses;
    }

    private static EvaluationResult evaluateContext(
        Id quoteId,
        QuoteContext context,
        List<Qu_Approval_Rule__mdt> activeRules,
        Map<String, Id> userRoleApproverIdByRoleName
    ) {
        EvaluationResult result = new EvaluationResult();
        Response response = new Response();
        response.approvalRequired = false;
        result.response = response;

        if (quoteId == null) {
            response.missingApprovers = 'Quote Id is required.';
            response.stepsJson = '[]';
            return result;
        }

        if (context == null) {
            response.missingApprovers = 'Quote was not found.';
            response.stepsJson = '[]';
            return result;
        }

        List<ApprovalStep> steps = evaluateRules(context, activeRules, userRoleApproverIdByRoleName);
        result.steps = steps;

        response.approvalRequired = !steps.isEmpty();
        response.stepsJson = JSON.serialize(steps);
        response.approvalSummary = buildSummary(steps);
        response.missingApprovers = buildMissingApproverSummary(steps);
        response.firstApproverId = steps.isEmpty() ? null : steps[0].approverId;
        return result;
    }

    private static Map<Id, QuoteContext> buildContexts(Set<Id> quoteIds) {
        Map<Id, QuoteContext> contextByQuoteId = new Map<Id, QuoteContext>();
        if (quoteIds == null || quoteIds.isEmpty()) {
            return contextByQuoteId;
        }

        Set<Id> ownerIds = new Set<Id>();
        Set<Id> opportunityIds = new Set<Id>();

        for (Quote quoteRecord : [
            SELECT Id, OwnerId, OpportunityId, Custom_SLA__c, Simple_Self_Quote__c,
                Complex_Custom_Product_Service__c,
                Renewal_Existing_Terms_Colocation__c, Non_Standard_Commercial_Terms__c,
                Non_Standard_Legal_Terms__c, Capacity_Reservation_KW__c, Total_MRR__c
            FROM Quote
            WHERE Id IN :quoteIds
        ]) {
            QuoteContext context = new QuoteContext();
            context.quoteRecord = quoteRecord;
            contextByQuoteId.put(quoteRecord.Id, context);

            if (quoteRecord.OwnerId != null && String.valueOf(quoteRecord.OwnerId).startsWith('005')) {
                ownerIds.add(quoteRecord.OwnerId);
            }
            if (quoteRecord.OpportunityId != null) {
                opportunityIds.add(quoteRecord.OpportunityId);
            }
        }

        Map<Id, User> ownerUsersById = ownerIds.isEmpty()
            ? new Map<Id, User>()
            : new Map<Id, User>([
                SELECT Id, ManagerId
                FROM User
                WHERE Id IN :ownerIds
            ]);

        for (QuoteContext context : contextByQuoteId.values()) {
            User ownerUser = ownerUsersById.get(context.quoteRecord.OwnerId);
            context.ownerManagerId = ownerUser == null ? null : ownerUser.ManagerId;
        }

        for (QuoteLineItem lineItem : [
            SELECT Id, QuoteId, Discount, Contract_Period__c, Is_Custom_Line_Item__c, Custom_Product_Type__c
            FROM QuoteLineItem
            WHERE QuoteId IN :quoteIds
        ]) {
            QuoteContext context = contextByQuoteId.get(lineItem.QuoteId);
            if (context == null) {
                continue;
            }
            context.quoteLines.add(lineItem);
            context.maxDiscount = Math.max(context.maxDiscount, nullToZero(lineItem.Discount));
            context.maxContractTerm = Math.max(context.maxContractTerm, nullToZero(lineItem.Contract_Period__c));
            context.hasSimpleCustomProduct = context.hasSimpleCustomProduct
                || (lineItem.Is_Custom_Line_Item__c == true && lineItem.Custom_Product_Type__c == 'Simple');
            context.hasComplexCustomProduct = context.hasComplexCustomProduct
                || (lineItem.Is_Custom_Line_Item__c == true && lineItem.Custom_Product_Type__c == 'Complex');
        }

        Map<Id, Id> quoteIdByOpportunityId = new Map<Id, Id>();
        for (QuoteContext context : contextByQuoteId.values()) {
            if (context.quoteRecord.OpportunityId != null) {
                quoteIdByOpportunityId.put(context.quoteRecord.OpportunityId, context.quoteRecord.Id);
            }
        }

        if (!opportunityIds.isEmpty() && Schema.getGlobalDescribe().containsKey('OpportunityTeamMember')) {
            for (SObject teamMember : Database.query(
                'SELECT OpportunityId, TeamMemberRole, UserId ' +
                'FROM OpportunityTeamMember ' +
                'WHERE OpportunityId IN :opportunityIds ' +
                'AND User.IsActive = true ' +
                'ORDER BY OpportunityId ASC, CreatedDate ASC'
            )) {
                Id quoteId = quoteIdByOpportunityId.get((Id) teamMember.get('OpportunityId'));
                QuoteContext context = contextByQuoteId.get(quoteId);
                String teamMemberRole = (String) teamMember.get('TeamMemberRole');
                if (
                    context != null &&
                    !String.isBlank(teamMemberRole) &&
                    !context.opportunityTeamUserIdByRole.containsKey(teamMemberRole)
                ) {
                    context.opportunityTeamUserIdByRole.put(teamMemberRole, (Id) teamMember.get('UserId'));
                }
            }
        }

        return contextByQuoteId;
    }

    private static List<Qu_Approval_Rule__mdt> getActiveRules() {
        return [
            SELECT Active__c, Persona__c, Persona_Sequence__c, Role_Name__c,
                Approver_Source__c, Rule_Type__c, Scenario_Label__c, Min_Value__c, Max_Value__c
            FROM Qu_Approval_Rule__mdt
            WHERE Active__c = true
            ORDER BY Persona_Sequence__c ASC, Scenario_Label__c ASC
        ];
    }

    private static Map<String, Id> resolveUserRoleApprovers(List<Qu_Approval_Rule__mdt> activeRules) {
        Set<String> userRoleNames = new Set<String>();
        for (Qu_Approval_Rule__mdt rule : activeRules) {
            if (rule.Approver_Source__c == 'User Role' && !String.isBlank(rule.Role_Name__c)) {
                userRoleNames.add(rule.Role_Name__c);
            }
        }

        Map<String, Id> userIdByRoleName = new Map<String, Id>();
        if (userRoleNames.isEmpty()) {
            return userIdByRoleName;
        }

        for (User userRecord : [
            SELECT Id, UserRole.Name
            FROM User
            WHERE IsActive = true
            AND UserRole.Name IN :userRoleNames
            ORDER BY UserRole.Name ASC, Name ASC
        ]) {
            if (!userIdByRoleName.containsKey(userRecord.UserRole.Name)) {
                userIdByRoleName.put(userRecord.UserRole.Name, userRecord.Id);
            }
        }

        return userIdByRoleName;
    }

    private static List<ApprovalStep> evaluateRules(
        QuoteContext context,
        List<Qu_Approval_Rule__mdt> activeRules,
        Map<String, Id> userRoleApproverIdByRoleName
    ) {
        Map<String, ApprovalStep> stepByPersona = new Map<String, ApprovalStep>();

        for (Qu_Approval_Rule__mdt rule : activeRules) {
            if (!matches(rule, context)) {
                continue;
            }

            Integer sequence = QuApprovalOrderConfig.getSequence(rule.Persona__c, rule.Persona_Sequence__c);
            String personaKey = rule.Persona__c;
            if (!stepByPersona.containsKey(personaKey)) {
                ApprovalStep step = new ApprovalStep();
                step.sequence = sequence;
                step.persona = rule.Persona__c;
                step.roleName = rule.Role_Name__c;
                step.approverSource = rule.Approver_Source__c;
                step.approverId = resolveApproverId(context, rule, userRoleApproverIdByRoleName);
                step.reasons = rule.Scenario_Label__c;
                stepByPersona.put(personaKey, step);
            } else {
                ApprovalStep existing = stepByPersona.get(personaKey);
                if (sequence < existing.sequence) {
                    existing.sequence = sequence;
                    existing.roleName = rule.Role_Name__c;
                    existing.approverSource = rule.Approver_Source__c;
                    existing.approverId = resolveApproverId(context, rule, userRoleApproverIdByRoleName);
                }
                existing.reasons += '; ' + rule.Scenario_Label__c;
            }
        }

        List<ApprovalStep> steps = new List<ApprovalStep>(stepByPersona.values());
        steps.sort(new ApprovalStepSorter());
        return steps;
    }

    private class ApprovalStepSorter implements Comparator<ApprovalStep> {
        public Integer compare(ApprovalStep leftStep, ApprovalStep rightStep) {
            Integer sequenceCompare = leftStep.sequence - rightStep.sequence;
            if (sequenceCompare != 0) {
                return sequenceCompare;
            }
            return leftStep.persona.compareTo(rightStep.persona);
        }
    }

    private static Boolean matches(Qu_Approval_Rule__mdt rule, QuoteContext context) {
        String ruleType = rule.Rule_Type__c;
        Boolean isRenewalExistingTerms = context.quoteRecord.Renewal_Existing_Terms_Colocation__c == true;
        Boolean isSimpleSelfQuote = context.quoteRecord.Simple_Self_Quote__c == true || context.hasSimpleCustomProduct;

        if (ruleType == 'ALL_QUOTES') {
            return true;
        }
        if (
            isRenewalExistingTerms &&
            (
                ruleType == 'STANDARD_LIST_PRICE' ||
                ruleType == 'CUSTOM_PRODUCT_SIMPLE' ||
                ruleType == 'CUSTOM_PRODUCT_COMPLEX' ||
                ruleType == 'DISCOUNT_RANGE' ||
                ruleType == 'DISCOUNT_MIN' ||
                ruleType == 'CONTRACT_TERM_RANGE'
            )
        ) {
            return false;
        }
        if (
            isSimpleSelfQuote &&
            (
                ruleType == 'STANDARD_LIST_PRICE' ||
                ruleType == 'CUSTOM_PRODUCT_COMPLEX' ||
                ruleType == 'DISCOUNT_RANGE' ||
                ruleType == 'DISCOUNT_MIN' ||
                ruleType == 'CONTRACT_TERM_RANGE'
            )
        ) {
            return false;
        }
        if (ruleType == 'STANDARD_LIST_PRICE') {
            return !context.quoteLines.isEmpty();
        }
        if (ruleType == 'CUSTOM_PRODUCT_SIMPLE') {
            return isSimpleSelfQuote;
        }
        if (ruleType == 'CUSTOM_PRODUCT_COMPLEX') {
            return context.quoteRecord.Complex_Custom_Product_Service__c == true || context.hasComplexCustomProduct;
        }
        if (ruleType == 'DISCOUNT_RANGE') {
            if (context.quoteLines.isEmpty()) {
                return false;
            }
            return isWithin(context.maxDiscount, rule.Min_Value__c, rule.Max_Value__c);
        }
        if (ruleType == 'DISCOUNT_MIN') {
            if (context.quoteLines.isEmpty()) {
                return false;
            }
            return context.maxDiscount > nullToZero(rule.Min_Value__c);
        }
        if (ruleType == 'CONTRACT_TERM_RANGE') {
            if (context.quoteLines.isEmpty()) {
                return false;
            }
            return isWithin(context.maxContractTerm, rule.Min_Value__c, rule.Max_Value__c);
        }
        if (ruleType == 'CUSTOM_SLA') {
            return context.quoteRecord.Custom_SLA__c == true;
        }
        if (ruleType == 'RENEWAL_EXISTING_TERMS_COLOCATION') {
            return context.quoteRecord.Renewal_Existing_Terms_Colocation__c == true;
        }
        if (ruleType == 'NON_STANDARD_COMMERCIAL') {
            return context.quoteRecord.Non_Standard_Commercial_Terms__c == true;
        }
        if (ruleType == 'NON_STANDARD_LEGAL') {
            return context.quoteRecord.Non_Standard_Legal_Terms__c == true;
        }
        if (ruleType == 'CAPACITY_MIN_KW') {
            return nullToZero(context.quoteRecord.Capacity_Reservation_KW__c) >= nullToZero(rule.Min_Value__c);
        }
        if (ruleType == 'STRATEGIC_KW_MIN') {
            return nullToZero(context.quoteRecord.Capacity_Reservation_KW__c) >= nullToZero(rule.Min_Value__c);
        }
        if (ruleType == 'STRATEGIC_MRR_MIN') {
            return nullToZero(context.quoteRecord.Total_MRR__c) >= nullToZero(rule.Min_Value__c);
        }

        return false;
    }

    private static Id resolveApproverId(
        QuoteContext context,
        Qu_Approval_Rule__mdt rule,
        Map<String, Id> userRoleApproverIdByRoleName
    ) {
        if (rule.Approver_Source__c == 'Quote Owner Manager') {
            return context.ownerManagerId;
        }

        if (rule.Approver_Source__c == 'Opportunity Team Role') {
            return context.opportunityTeamUserIdByRole.get(rule.Role_Name__c);
        }

        if (rule.Approver_Source__c == 'User Role') {
            return userRoleApproverIdByRoleName.get(rule.Role_Name__c);
        }

        return null;
    }

    private static String buildSummary(List<ApprovalStep> steps) {
        List<String> parts = new List<String>();
        for (ApprovalStep step : steps) {
            for (String reason : splitReasons(step.reasons)) {
                parts.add(step.sequence + '. ' + step.persona + ' - ' + reason);
            }
        }
        return String.join(parts, '\n');
    }

    private static List<String> splitReasons(String reasons) {
        List<String> splitReasonValues = new List<String>();
        if (String.isBlank(reasons)) {
            return splitReasonValues;
        }

        for (String reason : reasons.split(';')) {
            String trimmedReason = reason == null ? null : reason.trim();
            if (!String.isBlank(trimmedReason)) {
                splitReasonValues.add(trimmedReason);
            }
        }
        return splitReasonValues;
    }

    private static String buildMissingApproverSummary(List<ApprovalStep> steps) {
        List<String> missing = new List<String>();
        for (ApprovalStep step : steps) {
            if (step.approverId == null) {
                missing.add(step.persona + ' (' + step.roleName + ')');
            }
        }
        return missing.isEmpty() ? null : String.join(missing, '; ');
    }

    private static void populatePersonaOutputs(Response response, List<ApprovalStep> steps, Map<Id, User> usersById) {
        response.solutionArchitectRequired = false;
        response.vpDcOpsRequired = false;
        response.productManagerRequired = false;
        response.vpSalesRequired = false;
        response.financeRequired = false;
        response.legalRequired = false;
        response.cfoRequired = false;
        response.ceoRequired = false;

        for (ApprovalStep step : steps) {
            String username = usersById.containsKey(step.approverId) ? usersById.get(step.approverId).Username : null;
            if (step.persona == 'Solution Architect') {
                response.solutionArchitectRequired = true;
                response.solutionArchitectUsername = username;
            } else if (step.persona == 'VP DC Ops') {
                response.vpDcOpsRequired = true;
                response.vpDcOpsUsername = username;
            } else if (step.persona == 'Product Manager') {
                response.productManagerRequired = true;
                response.productManagerUsername = username;
            } else if (step.persona == 'VP Sales') {
                response.vpSalesRequired = true;
                response.vpSalesUsername = username;
            } else if (step.persona == 'Finance') {
                response.financeRequired = true;
                response.financeUsername = username;
            } else if (step.persona == 'Legal') {
                response.legalRequired = true;
                response.legalUsername = username;
            } else if (step.persona == 'CFO') {
                response.cfoRequired = true;
                response.cfoUsername = username;
            } else if (step.persona == 'CEO') {
                response.ceoRequired = true;
                response.ceoUsername = username;
            }
        }
    }

    private static Boolean isWithin(Decimal value, Decimal minValue, Decimal maxValue) {
        Decimal effectiveValue = nullToZero(value);
        return effectiveValue >= nullToZero(minValue)
            && (maxValue == null || effectiveValue <= maxValue);
    }

    private static Decimal nullToZero(Decimal value) {
        return value == null ? 0 : value;
    }
}