public with sharing class QuoteLineItemsController {

    public class QuoteLineWrapper {
        @AuraEnabled public String bundleProductId;
        @AuraEnabled public String bundleProductName;
        @AuraEnabled public Boolean isBundle;
        @AuraEnabled public QuoteLineItem lineItem;      // null for bundle header rows
        @AuraEnabled public String productName;
        @AuraEnabled public String productId;
        @AuraEnabled public Boolean isCustomItem;
        @AuraEnabled public String itemDescription;
        @AuraEnabled public String customHierarchyLevel;
        @AuraEnabled public String customHierarchyValue;
        @AuraEnabled public Decimal vendorCost;
        @AuraEnabled public Decimal markupPercent;
        @AuraEnabled public String costType;
        @AuraEnabled public Boolean hasSupportingDocument;
        @AuraEnabled public List<QuoteLineWrapper> children;

        public QuoteLineWrapper() {
            this.children = new List<QuoteLineWrapper>();
            this.isBundle = false;
        }
    }

    @AuraEnabled(cacheable=true)
    public static List<QuoteLineWrapper> getQuoteLineItems(Id quoteId) {

        // Step 1: Query all QuoteLineItems for this Quote
        List<QuoteLineItem> lineItems = [
            SELECT Id,
                   Quantity,
                   Contract_Period__c,
                   ListPrice,
                   UnitPrice,
                   Custom_List_Price__c,
                   Discount,
                   TotalPrice,
                   Existing_Quantity__c,
                   Existing_Unit_Price__c,
                   Existing_MRR__c,
                   Existing_TCV__c,
                   Margin__c,
                   Monthly_Total__c,
                   MRR__c,
                   Net_MRR__c,
                   Net_TCV__c,
                   Sub_Total__c,
                   Total_Price__c,
                   Revenue_Type__c,
                   Description,
                   Is_Custom_Line_Item__c,
                   Custom_Item_Name__c,
                   Custom_Hierarchy_Level__c,
                   Custom_L2_Category__c,
                   Vendor_Cost__c,
                   Markup_Percent__c,
                   Cost_Type__c,
                   Supporting_Document_Provided__c,
                   Bundle_Product__c,
                   Product2Id,
                   Product2.Name,
                   Product2.Parent_Product__c,
                   Product2.ProductCode
            FROM QuoteLineItem
            WHERE QuoteId = :quoteId
            ORDER BY LineNumber ASC
        ];

        // Step 2: Collect bundle parent Ids from the quote line itself.
        // Product catalog parent/relation setup is only configuration data; a line
        // belongs inside a bundle only when Bundle_Product__c is stamped on the QLI.
        Set<Id> parentProductIds = new Set<Id>();
        for (QuoteLineItem qli : lineItems) {
            Id effectiveParentId = resolveBundleParentId(qli);
            if (effectiveParentId != null) {
                parentProductIds.add(effectiveParentId);
            }
        }

        // Step 3: Query Bundle Product names by those Ids
        Map<Id, String> bundleNameById = new Map<Id, String>();
        if (!parentProductIds.isEmpty()) {
            for (Product2 p : [
                SELECT Id, Name
                FROM Product2
                WHERE Id IN :parentProductIds
            ]) {
                bundleNameById.put(p.Id, p.Name);
            }
        }

        // Step 4: Group line items by their explicit bundle parent
        Map<Id, QuoteLineWrapper> bundleWrapperMap = new Map<Id, QuoteLineWrapper>();
        List<QuoteLineWrapper> bundleWrappersInOrder = new List<QuoteLineWrapper>();
        List<QuoteLineWrapper> standaloneWrappers = new List<QuoteLineWrapper>();

        for (QuoteLineItem qli : lineItems) {
            Id parentId = resolveBundleParentId(qli);

            if (parentId != null && bundleNameById.containsKey(parentId)) {
                // Belongs to a bundle group
                if (!bundleWrapperMap.containsKey(parentId)) {
                    // Create the bundle header row
                    QuoteLineWrapper bundleWrapper = new QuoteLineWrapper();
                    bundleWrapper.isBundle        = true;
                    bundleWrapper.bundleProductId = parentId;
                    bundleWrapper.bundleProductName = bundleNameById.get(parentId);
                    bundleWrapper.lineItem        = null;
                    bundleWrapperMap.put(parentId, bundleWrapper);
                    bundleWrappersInOrder.add(bundleWrapper);
                }

                // Create child wrapper
                QuoteLineWrapper childWrapper = new QuoteLineWrapper();
                childWrapper.isBundle     = false;
                childWrapper.lineItem     = qli;
                childWrapper.productName  = resolveProductName(qli);
                childWrapper.productId    = qli.Product2Id;
                childWrapper.isCustomItem = qli.Is_Custom_Line_Item__c;
                childWrapper.itemDescription = qli.Description;
                childWrapper.customHierarchyLevel = resolveCustomHierarchyLevel(qli);
                childWrapper.customHierarchyValue = qli.Custom_L2_Category__c;
                childWrapper.vendorCost = qli.Vendor_Cost__c;
                childWrapper.markupPercent = qli.Markup_Percent__c;
                childWrapper.costType = qli.Cost_Type__c;
                childWrapper.hasSupportingDocument = qli.Supporting_Document_Provided__c;
                bundleWrapperMap.get(parentId).children.add(childWrapper);

            } else {
                // Pure standalone with no parent bundle — show as top-level
                QuoteLineWrapper standaloneWrapper = new QuoteLineWrapper();
                standaloneWrapper.isBundle    = false;
                standaloneWrapper.lineItem    = qli;
                standaloneWrapper.productName = resolveProductName(qli);
                standaloneWrapper.productId   = qli.Product2Id;
                standaloneWrapper.isCustomItem = qli.Is_Custom_Line_Item__c;
                standaloneWrapper.itemDescription = qli.Description;
                standaloneWrapper.customHierarchyLevel = resolveCustomHierarchyLevel(qli);
                standaloneWrapper.customHierarchyValue = qli.Custom_L2_Category__c;
                standaloneWrapper.vendorCost = qli.Vendor_Cost__c;
                standaloneWrapper.markupPercent = qli.Markup_Percent__c;
                standaloneWrapper.costType = qli.Cost_Type__c;
                standaloneWrapper.hasSupportingDocument = qli.Supporting_Document_Provided__c;
                standaloneWrappers.add(standaloneWrapper);
            }
        }

        List<QuoteLineWrapper> result = new List<QuoteLineWrapper>();
        result.addAll(bundleWrappersInOrder);
        result.addAll(standaloneWrappers);
        return result;
    }

    private static Id resolveBundleParentId(QuoteLineItem lineItem) {
        if (lineItem?.Bundle_Product__c != null) {
            return (Id) lineItem.Bundle_Product__c;
        }

        return null;
    }

    @AuraEnabled
    public static void updateQuoteLineItems(List<QuoteLineItem> lineItems) {
        if (lineItems == null || lineItems.isEmpty()) return;

        if (!QuoteLineItem.SObjectType.getDescribe().isUpdateable()) {
            throw new AuraHandledException('You do not have permission to edit line items.');
        }

        QuoteLineItemApprovalLockGuard.ensureLineValuesEditable(lineItems);

        Set<String> fieldsToValidate = new Set<String>();
        for (QuoteLineItem lineItem : lineItems) {
            fieldsToValidate.addAll(lineItem.getPopulatedFieldsAsMap().keySet());
        }
        fieldsToValidate.remove('Id');
        fieldsToValidate.remove('attributes');
        fieldsToValidate.remove('Product2Id');
        fieldsToValidate.remove('PricebookEntryId');
        fieldsToValidate.remove('QuoteId');

        if (requiresDiscountRecalculation(lineItems)) {
            fieldsToValidate.add('Discount');
        }
        if (requiresSalesPriceCalculation(lineItems)) {
            fieldsToValidate.add('UnitPrice');
        }

        Map<String, Schema.SObjectField> fieldMap = QuoteLineItem.SObjectType.getDescribe().fields.getMap();
        for (String fieldName : fieldsToValidate) {
            Schema.SObjectField fieldToken = fieldMap.get(fieldName);
            if (fieldToken != null && !fieldToken.getDescribe().isUpdateable()) {
                throw new AuraHandledException('Missing field-level edit permission.');
            }
        }

        applyDiscountMatrix(lineItems);
        applySalesPrice(lineItems);
        validateNetSellingPrice(lineItems);
        update lineItems;
    }

    private static void validateNetSellingPrice(List<QuoteLineItem> lineItems) {
        Set<Id> lineItemIds = new Set<Id>();
        for (QuoteLineItem lineItem : lineItems) {
            if (lineItem.Id != null) {
                lineItemIds.add(lineItem.Id);
            }
        }

        if (lineItemIds.isEmpty()) {
            return;
        }

        Map<Id, QuoteLineItem> existingById = new Map<Id, QuoteLineItem>([
            SELECT Id, ListPrice, UnitPrice, Quantity, Contract_Period__c, Discount,
                PricebookEntry.UnitPrice, PricebookEntry.Product2.Is_Coupon_Product__c
            FROM QuoteLineItem
            WHERE Id IN :lineItemIds
        ]);

        for (QuoteLineItem lineItem : lineItems) {
            QuoteLineItem existing = existingById.get(lineItem.Id);
            if (existing == null) {
                continue;
            }
            if (
                existing.PricebookEntry != null &&
                existing.PricebookEntry.Product2 != null &&
                existing.PricebookEntry.Product2.Is_Coupon_Product__c == true
            ) {
                continue;
            }

            Map<String, Object> changedFields = lineItem.getPopulatedFieldsAsMap();
            Decimal listPrice = existing.ListPrice;
            if ((listPrice == null || listPrice <= 0) && existing.PricebookEntry != null) {
                listPrice = existing.PricebookEntry.UnitPrice;
            }
            Decimal unitPrice = changedFields.containsKey('UnitPrice') ? lineItem.UnitPrice : existing.UnitPrice;
            Decimal quantity = changedFields.containsKey('Quantity') ? lineItem.Quantity : existing.Quantity;
            Decimal contractPeriod = changedFields.containsKey('Contract_Period__c')
                ? lineItem.Contract_Period__c
                : existing.Contract_Period__c;
            Decimal discount = changedFields.containsKey('Discount') ? lineItem.Discount : existing.Discount;

            if (listPrice == null || listPrice <= 0 || unitPrice == null) {
                continue;
            }

            Decimal effectiveQuantity = quantity == null ? 1 : quantity;
            Decimal effectiveContractPeriod = contractPeriod == null ? 1 : contractPeriod;
            Decimal netTotalPrice = unitPrice
                * effectiveContractPeriod
                * effectiveQuantity
                * (1 - ((discount == null ? 0 : discount) / 100));
            Decimal listPriceBaseline = listPrice * effectiveQuantity;
            if (netTotalPrice < listPriceBaseline) {
                throw new AuraHandledException('Selling price after discount cannot be less than List Price.');
            }
        }
    }

    private static void applySalesPrice(List<QuoteLineItem> lineItems) {
        Set<Id> lineItemIds = new Set<Id>();
        for (QuoteLineItem lineItem : lineItems) {
            lineItemIds.add(lineItem.Id);
        }

        if (lineItemIds.isEmpty()) {
            return;
        }

        Map<Id, QuoteLineItem> existingById = new Map<Id, QuoteLineItem>([
            SELECT Id, UnitPrice, Contract_Period__c, Is_Custom_Line_Item__c,
                PricebookEntry.UnitPrice, PricebookEntry.Product2.Is_Coupon_Product__c
            FROM QuoteLineItem
            WHERE Id IN :lineItemIds
        ]);

        for (QuoteLineItem lineItem : lineItems) {
            QuoteLineItem existing = existingById.get(lineItem.Id);
            if (existing == null || existing.Is_Custom_Line_Item__c) {
                continue;
            }

            Map<String, Object> changedFields = lineItem.getPopulatedFieldsAsMap();
            if (
                !changedFields.containsKey('Contract_Period__c') ||
                changedFields.containsKey('UnitPrice')
            ) {
                continue;
            }

            Decimal listPrice = existing.PricebookEntry == null ? null : existing.PricebookEntry.UnitPrice;

            if (listPrice == null) {
                continue;
            }

            Decimal calculatedPrice = listPrice;
            if (
                existing.PricebookEntry != null &&
                existing.PricebookEntry.Product2 != null &&
                existing.PricebookEntry.Product2.Is_Coupon_Product__c == true
            ) {
                calculatedPrice = -Math.abs(listPrice);
            }
            lineItem.UnitPrice = calculatedPrice;
        }
    }

    private static void applyDiscountMatrix(List<QuoteLineItem> lineItems) {
        List<QuoteLineItem> updatesNeedingDiscount = new List<QuoteLineItem>();

        for (QuoteLineItem lineItem : lineItems) {
            Map<String, Object> changedFields = lineItem.getPopulatedFieldsAsMap();
            if (
                changedFields.containsKey('Contract_Period__c') &&
                !changedFields.containsKey('Discount')
            ) {
                updatesNeedingDiscount.add(lineItem);
            }
        }

        if (updatesNeedingDiscount.isEmpty()) {
            return;
        }

        List<Discount_Matrix__c> matrixRows = [
            SELECT Min_Contract_Months__c, Max_Contract_Months__c, Discount__c
            FROM Discount_Matrix__c
            ORDER BY Min_Contract_Months__c ASC
        ];

        for (QuoteLineItem lineItem : updatesNeedingDiscount) {
            Decimal contractPeriod = lineItem.Contract_Period__c;
            lineItem.Discount = null;

            if (contractPeriod == null) {
                continue;
            }

            for (Discount_Matrix__c matrixRow : matrixRows) {
                if (
                    contractPeriod >= matrixRow.Min_Contract_Months__c &&
                    contractPeriod <= matrixRow.Max_Contract_Months__c
                ) {
                    lineItem.Discount = matrixRow.Discount__c;
                    break;
                }
            }
        }
    }

    private static Boolean requiresDiscountRecalculation(List<QuoteLineItem> lineItems) {
        for (QuoteLineItem lineItem : lineItems) {
            Map<String, Object> changedFields = lineItem.getPopulatedFieldsAsMap();
            if (
                changedFields.containsKey('Contract_Period__c') &&
                !changedFields.containsKey('Discount')
            ) {
                return true;
            }
        }

        return false;
    }

    private static Boolean requiresSalesPriceCalculation(List<QuoteLineItem> lineItems) {
        for (QuoteLineItem lineItem : lineItems) {
            Map<String, Object> changedFields = lineItem.getPopulatedFieldsAsMap();
            if (
                changedFields.containsKey('Contract_Period__c') &&
                !changedFields.containsKey('UnitPrice')
            ) {
                return true;
            }
        }

        return false;
    }

    @AuraEnabled(cacheable=true)
    public static List<Map<String, String>> getRevenueTypeOptions() {
        List<Map<String, String>> options = new List<Map<String, String>>();
        for (Schema.PicklistEntry entry : QuoteLineItem.Revenue_Type__c.getDescribe().getPicklistValues()) {
            if (entry.isActive()) {
                options.add(new Map<String, String>{
                    'label' => entry.getLabel(),
                    'value' => entry.getValue()
                });
            }
        }
        return options;
    }

    @AuraEnabled
    public static void deleteQuoteLineItems(List<Id> lineItemIds) {
        if (lineItemIds == null || lineItemIds.isEmpty()) return;

        if (!QuoteLineItem.SObjectType.getDescribe().isDeletable()) {
            throw new AuraHandledException('You do not have permission to delete line items.');
        }

        QuoteLineItemApprovalLockGuard.ensureLinesEditable(new Set<Id>(lineItemIds));

        List<QuoteLineItem> toDelete = [
            SELECT Id
            FROM QuoteLineItem
            WHERE Id IN :lineItemIds
        ];
        if (!toDelete.isEmpty()) {
            delete toDelete;
        }
    }

    private static String resolveProductName(QuoteLineItem lineItem) {
        if (lineItem.Is_Custom_Line_Item__c && !String.isBlank(lineItem.Custom_Item_Name__c)) {
            return lineItem.Custom_Item_Name__c;
        }

        return lineItem.Product2 != null ? lineItem.Product2.Name : null;
    }

    private static String resolveCustomHierarchyLevel(QuoteLineItem lineItem) {
        if (!String.isBlank(lineItem.Custom_Hierarchy_Level__c)) {
            return lineItem.Custom_Hierarchy_Level__c;
        }

        return lineItem.Is_Custom_Line_Item__c && !String.isBlank(lineItem.Custom_L2_Category__c)
            ? 'L2'
            : null;
    }
}