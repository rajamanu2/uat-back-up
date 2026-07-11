public with sharing class QuApprovalAssigneeAction {
    public class Request {
        @InvocableVariable(required=true)
        public Id quoteId;

        @InvocableVariable(required=true)
        public String approverUsername;
    }

    @InvocableMethod(
        label='Set Qu Quote Approval Assignee'
        description='Stores the current approval assignee on the Quote so Flow Orchestration approval steps can resolve a real user.'
    )
    public static void setAssignee(List<Request> requests) {
        if (requests == null || requests.isEmpty()) {
            return;
        }

        Set<String> usernames = new Set<String>();
        for (Request request : requests) {
            if (request != null && !String.isBlank(request.approverUsername)) {
                usernames.add(request.approverUsername);
            }
        }

        Map<String, User> usersByUsername = new Map<String, User>();
        if (!usernames.isEmpty()) {
            for (User userRecord : [
                SELECT Id, Username
                FROM User
                WHERE Username IN :usernames
                AND IsActive = true
            ]) {
                usersByUsername.put(userRecord.Username, userRecord);
            }
        }

        List<Quote> updates = new List<Quote>();
        for (Request request : requests) {
            if (request == null || request.quoteId == null) {
                continue;
            }

            User approver = usersByUsername.get(request.approverUsername);
            updates.add(new Quote(
                Id = request.quoteId,
                Approval_Assigned_To__c = approver == null ? null : approver.Id
            ));
        }

        if (!updates.isEmpty()) {
            update updates;
        }
    }
}