public with sharing class QuSimpleApprovalSubmitAction {
    private static final String STATUS_PENDING = 'Pending Approval';
    private static final String MISSING_OPPORTUNITY_TEAM_USER_MESSAGE =
        'No Active users found in Opportunity Team please contact system Admin';

    @TestVisible
    private static Map<Id, String> existingSubmissionNameByQuoteIdForTest = new Map<Id, String>();

    @TestVisible
    private static String approvalErrorForTest;

    public class Request {
        @InvocableVariable(required=true)
        public Id quoteId;
    }

    public class Response {
        @InvocableVariable
        public Boolean submitted;

        @InvocableVariable
        public String message;

        @InvocableVariable
        public String approverUsername;
    }

    @InvocableMethod(
        label='Submit Qu Quote for Simple Approval'
        description='Evaluates Qu approval routing and submits the quote to Salesforce simple approval for the first approver.'
    )
    public static List<Response> submit(List<Request> requests) {
        List<Response> responses = new List<Response>();
        for (Request request : requests) {
            responses.add(submitOne(request == null ? null : request.quoteId));
        }
        return responses;
    }

    private static Response submitOne(Id quoteId) {
        return submitOne(quoteId, null);
    }

    @TestVisible
    private static Response submitOneForTest(Id quoteId, QuApprovalRoutingAction.Response routing) {
        return submitOne(quoteId, routing);
    }

    private static Response submitOne(Id quoteId, QuApprovalRoutingAction.Response testRouting) {
        Response response = new Response();
        response.submitted = false;

        if (quoteId == null) {
            response.message = 'Quote Id is required.';
            return response;
        }

        String existingSubmissionName = getExistingInProgressSubmissionName(quoteId);
        if (!String.isBlank(existingSubmissionName)) {
            update new Quote(
                Id = quoteId,
                Status = 'In Review',
                Approval_Status__c = STATUS_PENDING,
                Approval_Reasons__c = 'Existing in-progress approval submission: ' + existingSubmissionName
            );
            lockQuote(quoteId);
            response.message = 'Quote already has an in-progress approval submission: ' + existingSubmissionName;
            return response;
        }

        QuApprovalRoutingAction.Response routing;
        if (testRouting == null) {
            QuApprovalRoutingAction.Request routingRequest = new QuApprovalRoutingAction.Request();
            routingRequest.quoteId = quoteId;
            routing = QuApprovalRoutingAction.evaluate(
                new List<QuApprovalRoutingAction.Request>{ routingRequest }
            )[0];
        } else {
            routing = testRouting;
        }

        if (routing.approvalRequired != true) {
            update new Quote(Id = quoteId, Status = 'Approved');
            response.submitted = false;
            response.message = 'No approval required. Quote was marked Approved.';
            return response;
        }

        if (!String.isBlank(routing.missingApprovers)) {
            update new Quote(
                Id = quoteId,
                Status = 'Rejected',
                Approval_Status__c = 'Rejected',
                Approval_Reasons__c = MISSING_OPPORTUNITY_TEAM_USER_MESSAGE
            );
            response.message = MISSING_OPPORTUNITY_TEAM_USER_MESSAGE;
            return response;
        }

        QuApprovalRoutingAction.ApprovalStep firstStep = getFirstStep(routing.stepsJson);
        String firstApproverUsername = getUsername(firstStep == null ? null : firstStep.approverId);

        if (String.isBlank(firstApproverUsername)) {
            response.message = 'No first approver username was resolved.';
            return response;
        }

        update new Quote(
            Id = quoteId,
            Status = 'In Review',
            Approval_Assigned_To__c = firstStep.approverId,
            Approval_Status__c = STATUS_PENDING,
            Current_Approval_Sequence__c = firstStep.sequence,
            Approval_Reasons__c = routing.approvalSummary
        );

        String approvalError = submitApproval(quoteId, routing.approvalSummary, firstApproverUsername);
        if (!String.isBlank(approvalError)) {
            response.message = 'Approval submission failed: ' + approvalError;
            return response;
        }

        lockQuote(quoteId);
        QuoteApprovalWorkItemNotificationHandler.notifyAssignedApprover(firstStep.approverId, quoteId);

        response.submitted = true;
        response.approverUsername = firstApproverUsername;
        response.message = 'Submitted to ' + firstApproverUsername + '.';
        return response;
    }

    @TestVisible
    private static String submitApproval(Id quoteId, String approvalSummary, String firstApproverUsername) {
        if (Test.isRunningTest()) {
            return approvalErrorForTest;
        }

        Invocable.Action approvalAction = Invocable.Action.createCustomAction(
            'flow',
            'standard_approvals__ProcSimpleAppvl'
        );
        approvalAction.setInvocationParameter('recordId', String.valueOf(quoteId));
        approvalAction.setInvocationParameter('submitter', UserInfo.getUserId());
        approvalAction.setInvocationParameter('submissionComments', '');
        approvalAction.setInvocationParameter('submissionInformation', approvalSummary);
        approvalAction.setInvocationParameter('firstApprover', firstApproverUsername);
        List<Invocable.Action.Result> approvalResults = approvalAction.invoke();
        if (!approvalResults.isEmpty() && !approvalResults[0].isSuccess()) {
            return String.valueOf(approvalResults[0].getErrors());
        }
        return null;
    }

    @TestVisible
    private static String getExistingInProgressSubmissionName(Id quoteId) {
        if (Test.isRunningTest() && existingSubmissionNameByQuoteIdForTest.containsKey(quoteId)) {
            return existingSubmissionNameByQuoteIdForTest.get(quoteId);
        }

        List<ApprovalSubmission> existingSubmissions = [
            SELECT Id, Name
            FROM ApprovalSubmission
            WHERE RelatedRecordId = :quoteId
            AND Status = 'InProgress'
            LIMIT 1
        ];
        return existingSubmissions.isEmpty() ? null : existingSubmissions[0].Name;
    }

    private static void lockQuote(Id quoteId) {
        // UAT does not enable the Apex approval lock/unlock preference. Locking
        // is enforced by Quote/QuoteLineItem validation guards instead.
    }

    @TestVisible
    private static QuApprovalRoutingAction.ApprovalStep getFirstStep(String stepsJson) {
        List<QuApprovalRoutingAction.ApprovalStep> steps = parseSteps(stepsJson);
        return steps.isEmpty() ? null : steps[0];
    }

    @TestVisible
    private static List<QuApprovalRoutingAction.ApprovalStep> parseSteps(String stepsJson) {
        if (String.isBlank(stepsJson)) {
            return new List<QuApprovalRoutingAction.ApprovalStep>();
        }
        return (List<QuApprovalRoutingAction.ApprovalStep>) JSON.deserialize(
            stepsJson,
            List<QuApprovalRoutingAction.ApprovalStep>.class
        );
    }

    @TestVisible
    private static String getUsername(Id userId) {
        if (userId == null) {
            return null;
        }
        List<User> users = [
            SELECT Username
            FROM User
            WHERE Id = :userId
            LIMIT 1
        ];
        return users.isEmpty() ? null : users[0].Username;
    }
}