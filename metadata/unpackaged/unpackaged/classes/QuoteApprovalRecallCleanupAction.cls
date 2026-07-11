public without sharing class QuoteApprovalRecallCleanupAction {
    public class Request {
        @InvocableVariable(required=true)
        public Id quoteId;
    }

    @InvocableMethod(
        label='Clear Quote Approval On Recall'
        description='Clears quote approval lock fields after an approval work item is recalled.'
    )
    public static void clearQuoteApproval(List<Request> requests) {
        if (requests == null || requests.isEmpty()) {
            return;
        }

        Set<Id> quoteIds = new Set<Id>();
        String quoteKeyPrefix = Quote.SObjectType.getDescribe().getKeyPrefix();
        for (Request request : requests) {
            if (request == null || request.quoteId == null) {
                continue;
            }
            if (!String.valueOf(request.quoteId).startsWith(quoteKeyPrefix)) {
                continue;
            }
            quoteIds.add(request.quoteId);
        }

        if (quoteIds.isEmpty()) {
            return;
        }

        List<Quote> quotesToUpdate = new List<Quote>();
        for (Id quoteId : quoteIds) {
            quotesToUpdate.add(new Quote(
                Id = quoteId,
                Status = 'Draft',
                Approval_Status__c = null,
                Approval_Assigned_To__c = null,
                Current_Approval_Sequence__c = null,
                Current_Approver__c = null
            ));
        }

        update quotesToUpdate;
    }
}