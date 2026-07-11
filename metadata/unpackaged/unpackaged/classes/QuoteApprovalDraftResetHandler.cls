public without sharing class QuoteApprovalDraftResetHandler {
    private static final Set<String> APPROVAL_REASON_PREVIEW_STATUSES = new Set<String>{ 'Needs Review', 'In Review' };
    private static final String STATUS_PENDING_APPROVAL = 'Pending Approval';
    private static final String LOCKED_QUOTE_ERROR =
        'Quote is pending approval. Quote values cannot be changed until approval is completed.';
    private static final Set<String> PENDING_APPROVAL_ALLOWED_FIELDS = new Set<String>{
        'Status',
        'Approval_Status__c',
        'Approval_Reasons__c',
        'Approval_Assigned_To__c',
        'Current_Approval_Sequence__c',
        'Current_Approver__c',
        'Approval_Submitted_Date__c',
        'Approval_Completed_Date__c',
        'Reject_Comments__c'
    };

    public static void preventPendingApprovalEdits(List<Quote> newQuotes, Map<Id, Quote> oldQuoteMap) {
        if (newQuotes == null || oldQuoteMap == null) {
            return;
        }

        Map<String, Schema.SObjectField> quoteFields = Schema.SObjectType.Quote.fields.getMap();
        for (Quote quoteRecord : newQuotes) {
            Quote oldQuote = oldQuoteMap.get(quoteRecord.Id);
            if (oldQuote == null || oldQuote.Approval_Status__c != STATUS_PENDING_APPROVAL) {
                continue;
            }
            if (quoteRecord.Status == 'Draft' && oldQuote.Status != 'Draft') {
                continue;
            }

            for (String fieldName : quoteRecord.getPopulatedFieldsAsMap().keySet()) {
                if (fieldName == 'Id' || !quoteFields.containsKey(fieldName)) {
                    continue;
                }
                Schema.DescribeFieldResult fieldDescribe = quoteFields.get(fieldName).getDescribe();
                if (PENDING_APPROVAL_ALLOWED_FIELDS.contains(fieldName)) {
                    continue;
                }
                if (!fieldDescribe.isUpdateable() || fieldDescribe.isCalculated()) {
                    continue;
                }

                Object oldValue = oldQuote.get(fieldName);
                Object newValue = quoteRecord.get(fieldName);
                if (!valuesAreEqual(oldValue, newValue)) {
                    quoteRecord.addError(LOCKED_QUOTE_ERROR);
                    break;
                }
            }
        }
    }

    private static Boolean valuesAreEqual(Object leftValue, Object rightValue) {
        if (leftValue == rightValue) {
            return true;
        }
        if (leftValue == null || rightValue == null) {
            return false;
        }
        return String.valueOf(leftValue) == String.valueOf(rightValue);
    }

    public static void populateApprovalSummaryOnInReview(List<Quote> newQuotes, Map<Id, Quote> oldQuoteMap) {
        if (newQuotes == null || oldQuoteMap == null) {
            return;
        }

        List<QuApprovalRoutingAction.Request> routingRequests = new List<QuApprovalRoutingAction.Request>();
        Map<Id, Quote> quoteById = new Map<Id, Quote>();
        for (Quote quoteRecord : newQuotes) {
            Quote oldQuote = oldQuoteMap.get(quoteRecord.Id);
            if (
                oldQuote == null ||
                !APPROVAL_REASON_PREVIEW_STATUSES.contains(quoteRecord.Status) ||
                oldQuote.Status == quoteRecord.Status ||
                (
                    quoteRecord.Approval_Status__c == STATUS_PENDING_APPROVAL &&
                    !String.isBlank(quoteRecord.Approval_Reasons__c)
                )
            ) {
                continue;
            }

            QuApprovalRoutingAction.Request request = new QuApprovalRoutingAction.Request();
            request.quoteId = quoteRecord.Id;
            routingRequests.add(request);
            quoteById.put(quoteRecord.Id, quoteRecord);
        }

        if (routingRequests.isEmpty()) {
            return;
        }

        List<QuApprovalRoutingAction.Response> routingResponses = QuApprovalRoutingAction.evaluate(routingRequests);
        for (Integer index = 0; index < routingResponses.size(); index++) {
            QuApprovalRoutingAction.Response response = routingResponses[index];
            Quote quoteRecord = quoteById.get(routingRequests[index].quoteId);
            if (quoteRecord == null) {
                continue;
            }

            quoteRecord.Approval_Reasons__c = String.isBlank(response.approvalSummary) ? null : response.approvalSummary;
        }
    }

    public static void clearApprovalSummaryOnDraft(List<Quote> newQuotes, Map<Id, Quote> oldQuoteMap) {
        if (newQuotes == null || oldQuoteMap == null) {
            return;
        }

        for (Quote quoteRecord : newQuotes) {
            Quote oldQuote = oldQuoteMap.get(quoteRecord.Id);
            if (oldQuote == null || quoteRecord.Status != 'Draft' || oldQuote.Status == 'Draft') {
                continue;
            }

            quoteRecord.Approval_Reasons__c = null;
            quoteRecord.Approval_Assigned_To__c = null;
            quoteRecord.Current_Approval_Sequence__c = null;
            quoteRecord.Current_Approver__c = null;

            if (quoteRecord.Approval_Status__c != 'Rejected') {
                quoteRecord.Approval_Status__c = null;
            }
        }
    }
}