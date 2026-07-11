public without sharing class QuoteLineItemApprovalLockGuard {
    private static final String STATUS_PENDING = 'Pending Approval';
    private static final String ERROR_MESSAGE =
        'Quote is pending approval. Quote line item values cannot be changed until approval is completed.';
    private static final Set<String> LOCKED_VALUE_FIELDS = new Set<String>{
        'Product2Id',
        'PricebookEntryId',
        'Quantity',
        'UnitPrice',
        'Discount',
        'Contract_Period__c',
        'Revenue_Type__c',
        'Existing_Quantity__c',
        'Existing_Unit_Price__c',
        'Existing_MRR__c',
        'Existing_TCV__c',
        'Monthly_Total__c',
        'MRR__c',
        'Net_MRR__c',
        'Net_TCV__c',
        'NRC__c',
        'Subtotal',
        'Sub_Total__c',
        'TCV__c',
        'TotalPrice',
        'Total_Price__c',
        'Custom_List_Price__c',
        'Margin__c',
        'Markup_Percent__c',
        'Vendor_Cost__c',
        'Cost_Type__c',
        'Data_Center__c',
        'Is_Custom_Line_Item__c',
        'Custom_Item_Name__c',
        'Custom_Product_Type__c',
        'Custom_Hierarchy_Level__c',
        'Custom_L2_Category__c',
        'Custom_L3_Category__c',
        'Custom_L4_Category__c'
    };

    public static void preventChanges(List<QuoteLineItem> newLines, List<QuoteLineItem> oldLines) {
        Map<Id, QuoteLineItem> linesByQuoteId = new Map<Id, QuoteLineItem>();
        Map<Id, QuoteLineItem> oldLineMap = oldLines == null
            ? new Map<Id, QuoteLineItem>()
            : new Map<Id, QuoteLineItem>(oldLines);

        if (newLines == null) {
            collectLinesByQuoteId(linesByQuoteId, oldLines);
        } else {
            for (QuoteLineItem lineItem : newLines) {
                if (lineItem.Id == null || hasLockedValueChange(lineItem, oldLineMap.get(lineItem.Id))) {
                    collectLineByQuoteId(linesByQuoteId, lineItem);
                }
            }
        }

        if (linesByQuoteId.isEmpty()) {
            return;
        }

        for (Quote quoteRecord : [
            SELECT Id, Approval_Status__c
            FROM Quote
            WHERE Id IN :linesByQuoteId.keySet()
        ]) {
            if (quoteRecord.Approval_Status__c == STATUS_PENDING) {
                linesByQuoteId.get(quoteRecord.Id).addError(ERROR_MESSAGE);
            }
        }
    }

    public static void ensureLineValuesEditable(List<QuoteLineItem> lineItems) {
        if (lineItems == null || lineItems.isEmpty()) {
            return;
        }

        Set<Id> lineItemIds = new Set<Id>();
        for (QuoteLineItem lineItem : lineItems) {
            if (lineItem.Id != null && hasLockedValueFieldPopulated(lineItem)) {
                lineItemIds.add(lineItem.Id);
            }
        }
        ensureLinesEditable(lineItemIds);
    }

    public static void ensureQuoteEditable(Id quoteId) {
        if (quoteId == null) {
            return;
        }

        List<Quote> quoteRecords = [
            SELECT Id, Approval_Status__c
            FROM Quote
            WHERE Id = :quoteId
            LIMIT 1
        ];
        if (!quoteRecords.isEmpty() && quoteRecords[0].Approval_Status__c == STATUS_PENDING) {
            throw new AuraHandledException(ERROR_MESSAGE);
        }
    }

    public static void ensureLinesEditable(Set<Id> lineItemIds) {
        if (lineItemIds == null || lineItemIds.isEmpty()) {
            return;
        }

        Set<Id> quoteIds = new Set<Id>();
        for (QuoteLineItem lineItem : [
            SELECT QuoteId
            FROM QuoteLineItem
            WHERE Id IN :lineItemIds
        ]) {
            if (lineItem.QuoteId != null) {
                quoteIds.add(lineItem.QuoteId);
            }
        }

        for (Id quoteId : quoteIds) {
            ensureQuoteEditable(quoteId);
        }
    }

    private static void collectLinesByQuoteId(
        Map<Id, QuoteLineItem> linesByQuoteId,
        List<QuoteLineItem> lineItems
    ) {
        if (lineItems == null) {
            return;
        }

        for (QuoteLineItem lineItem : lineItems) {
            collectLineByQuoteId(linesByQuoteId, lineItem);
        }
    }

    private static void collectLineByQuoteId(
        Map<Id, QuoteLineItem> linesByQuoteId,
        QuoteLineItem lineItem
    ) {
        if (lineItem.QuoteId != null && !linesByQuoteId.containsKey(lineItem.QuoteId)) {
            linesByQuoteId.put(lineItem.QuoteId, lineItem);
        }
    }

    private static Boolean hasLockedValueFieldPopulated(QuoteLineItem lineItem) {
        for (String fieldName : lineItem.getPopulatedFieldsAsMap().keySet()) {
            if (LOCKED_VALUE_FIELDS.contains(fieldName)) {
                return true;
            }
        }
        return false;
    }

    private static Boolean hasLockedValueChange(QuoteLineItem newLine, QuoteLineItem oldLine) {
        if (oldLine == null) {
            return true;
        }

        for (String fieldName : LOCKED_VALUE_FIELDS) {
            if (!valuesAreEqual(oldLine.get(fieldName), newLine.get(fieldName))) {
                return true;
            }
        }
        return false;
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
}