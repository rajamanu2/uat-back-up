public with sharing class BundleProductController {
    private static final String CUSTOM_PRODUCT_CODE = Label.Custom_Line_Item_Product_Code;
    private static final String CUSTOM_PRODUCT_NAME = Label.Custom_Line_Item_Product_Name;
    private static final String CUSTOM_PRODUCT_FAMILY = 'Custom Family';
    private static final Set<String> CUSTOM_HIERARCHY_LEVELS = new Set<String>{ 'L1', 'L2', 'L3', 'L4' };

    @AuraEnabled(cacheable=true)
    public static List<Product2> getBundleProducts() {
        return [
            SELECT Id, Name
            FROM Product2
            WHERE Product_Type__c = 'Bundle'
            AND IsActive = true
        ];
    }

    @AuraEnabled(cacheable=true)
    public static List<Product2> getChildProducts(Id bundleId) {
        return [
            SELECT Id, Name
            FROM Product2
            WHERE Parent_Product__c = :bundleId
            AND IsActive = true
        ];
    }

    @AuraEnabled
    public static void createQuoteLineItems(Id quoteId, List<Wrapper> items) {
        if (quoteId == null) {
            throw new AuraHandledException('Quote Id is missing');
        }

        if (items == null || items.isEmpty()) {
            throw new AuraHandledException('No items received');
        }

        Quote q = [
            SELECT Pricebook2Id, BillingState, Approval_Status__c
            FROM Quote
            WHERE Id = :quoteId
            LIMIT 1
        ];
        QuoteLineItemApprovalLockGuard.ensureQuoteEditable(quoteId);

        if (q.Pricebook2Id == null) {
            throw new AuraHandledException('Quote has no Pricebook assigned.');
        }

        normalizeQuoteBillingState(q);

        Set<Id> productIds = new Set<Id>();
        Boolean hasCustomItems = false;
        for (Wrapper w : items) {
            if (w == null || w.quantity == null || w.quantity <= 0) {
                continue;
            }

            if (w.contractPeriod == null || w.contractPeriod <= 0) {
                throw new AuraHandledException('Enter a term in months for each selected product before saving.');
            }

            if (w.isCustom == true) {
                applyCustomCalculatedUnitPrice(w);
                validateCustomItem(w);
                hasCustomItems = true;
                continue;
            }

            if (String.isBlank(w.productId)) {
                continue;
            }

            productIds.add((Id) w.productId);
        }

        Map<Id, PricebookEntry> pbeMap = ensureQuotePricebookEntries(q.Pricebook2Id, productIds);
        List<Discount_Matrix__c> discountMatrixRows = hasCustomItems
            ? [
                SELECT Min_Contract_Months__c, Max_Contract_Months__c, Discount__c
                FROM Discount_Matrix__c
                ORDER BY Min_Contract_Months__c ASC
            ]
            : new List<Discount_Matrix__c>();

        List<QuoteLineItem> qliList = new List<QuoteLineItem>();
        Map<Integer, Decimal> customUnitPricesByLineIndex = new Map<Integer, Decimal>();
        PricebookEntry customPricebookEntry = null;

        for (Wrapper w : items) {
            if (w == null || w.quantity == null || w.quantity <= 0) {
                continue;
            }

            if (w.isCustom == true) {
                if (customPricebookEntry == null) {
                    customPricebookEntry = ensureCustomPricebookEntry(q.Pricebook2Id);
                }

                Decimal customUnitPrice = calculateCustomUnitPrice(w);
                Integer qliIndex = qliList.size();
                qliList.add(new QuoteLineItem(
                    QuoteId = quoteId,
                    PricebookEntryId = customPricebookEntry.Id,
                    Quantity = w.quantity,
                    UnitPrice = customUnitPrice,
                    Custom_List_Price__c = customUnitPrice,
                    Product2Id = customPricebookEntry.Product2Id,
                    Contract_Period__c = w.contractPeriod,
                    Discount = resolveDiscountForContractPeriod(w.contractPeriod, discountMatrixRows),
                    Description = w.description,
                    Is_Custom_Line_Item__c = true,
                    Custom_Item_Name__c = CUSTOM_PRODUCT_NAME,
                    Custom_Product_Description__c = buildCustomProductDescription(w, customUnitPrice),
                    Custom_Hierarchy_Level__c = normalizeCustomHierarchyLevel(w.customHierarchyLevel),
                    Custom_L2_Category__c = w.customL2Value,
                    Custom_L3_Category__c = w.customL3Value,
                    Custom_L4_Category__c = w.customL4Value,
                    Vendor_Cost__c = w.vendorCost,
                    Markup_Percent__c = w.markupPercent,
                    Cost_Type__c = w.costType,
                    Supporting_Document_Provided__c = w.hasSupportingDocument
                ));
                customUnitPricesByLineIndex.put(qliIndex, customUnitPrice);
                continue;
            }

            if (String.isBlank(w.productId)) {
                continue;
            }

            Id productId = (Id) w.productId;

            PricebookEntry pbe = pbeMap.get(productId);
            if (pbe == null) {
                continue;
            }

                qliList.add(new QuoteLineItem(
                    QuoteId = quoteId,
                    PricebookEntryId = pbe.Id,
                    Quantity = w.quantity,
                    UnitPrice = pbe.UnitPrice,
                    Product2Id = productId,
                    Bundle_Product__c = String.isBlank(w.bundleProductId) ? null : (Id) w.bundleProductId,
                    Contract_Period__c = w.contractPeriod,
                    Data_Center__c = normalizeDataCenter(w.dataCenter)
                ));
        }

        if (qliList.isEmpty()) {
            throw new AuraHandledException('No valid products selected or products are not active in the Quote\'s Pricebook.');
        }

        try {
            insert qliList;
            applyCustomUnitPricesAfterInsert(qliList, customUnitPricesByLineIndex);
            if (hasCustomItems) {
                update new Quote(
                    Id = quoteId,
                    Custom_Item_Review_Required__c = true
                );
            }
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    private static void applyCustomUnitPricesAfterInsert(
        List<QuoteLineItem> quoteLineItems,
        Map<Integer, Decimal> customUnitPricesByLineIndex
    ) {
        if (customUnitPricesByLineIndex == null || customUnitPricesByLineIndex.isEmpty()) {
            return;
        }

        List<QuoteLineItem> customPriceUpdates = new List<QuoteLineItem>();
        for (Integer lineIndex : customUnitPricesByLineIndex.keySet()) {
            if (lineIndex >= 0 && lineIndex < quoteLineItems.size()) {
                Decimal customUnitPrice = customUnitPricesByLineIndex.get(lineIndex);
                if (customUnitPrice == null) {
                    continue;
                }

                customPriceUpdates.add(new QuoteLineItem(
                    Id = quoteLineItems[lineIndex].Id,
                    UnitPrice = customUnitPrice,
                    Custom_List_Price__c = customUnitPrice
                ));
            }
        }

        if (!customPriceUpdates.isEmpty()) {
            update customPriceUpdates;
        }
    }

    private static void applyCustomCalculatedUnitPrice(Wrapper item) {
        item.unitPrice = calculateCustomUnitPrice(item);
    }

    @TestVisible
    private static void normalizeQuoteBillingState(Quote quoteRecord) {
        if (
            quoteRecord == null ||
            String.isBlank(quoteRecord.BillingState) ||
            hasBillingStateCode(quoteRecord.Id)
        ) {
            return;
        }

        update new Quote(
            Id = quoteRecord.Id,
            BillingState = null
        );
    }

    private static Boolean hasBillingStateCode(Id quoteId) {
        if (
            quoteId == null ||
            !Schema.sObjectType.Quote.fields.getMap().containsKey('BillingStateCode')
        ) {
            return false;
        }

        SObject quoteRecord = Database.query(
            'SELECT BillingStateCode FROM Quote WHERE Id = :quoteId LIMIT 1'
        );
        return !String.isBlank((String) quoteRecord.get('BillingStateCode'));
    }

    private static Decimal calculateCustomUnitPrice(Wrapper item) {
        if (item == null || item.vendorCost == null || item.markupPercent == null) {
            return null;
        }

        return item.vendorCost + (item.vendorCost * item.markupPercent / 100);
    }

    private static String buildCustomProductDescription(Wrapper item, Decimal customUnitPrice) {
        if (item == null) {
            return null;
        }

        return String.isBlank(item.description) ? null : item.description.trim();
    }

    private static String formatDecimalValue(Decimal value, Integer scale) {
        if (value == null) {
            return null;
        }

        return String.valueOf(value.setScale(scale));
    }

    private static Decimal resolveDiscountForContractPeriod(
        Decimal contractPeriod,
        List<Discount_Matrix__c> discountMatrixRows
    ) {
        if (contractPeriod == null || discountMatrixRows == null || discountMatrixRows.isEmpty()) {
            return null;
        }

        for (Discount_Matrix__c matrixRow : discountMatrixRows) {
            if (
                contractPeriod >= matrixRow.Min_Contract_Months__c &&
                contractPeriod <= matrixRow.Max_Contract_Months__c
            ) {
                return matrixRow.Discount__c;
            }
        }

        return null;
    }

    private static void validateCustomItem(Wrapper item) {
        if (
            !String.isBlank(item.customHierarchyLevel) &&
            !CUSTOM_HIERARCHY_LEVELS.contains(normalizeCustomHierarchyLevel(item.customHierarchyLevel))
        ) {
            throw new AuraHandledException('Select a valid hierarchy level for the custom line item.');
        }
        if (item.unitPrice == null || item.unitPrice <= 0) {
            throw new AuraHandledException('Enter a sales price for the custom line item.');
        }
        if (item.vendorCost == null || item.vendorCost < 0) {
            throw new AuraHandledException('Enter a vendor cost for the custom line item.');
        }
        if (item.markupPercent == null || item.markupPercent < 0) {
            throw new AuraHandledException('Enter a markup percentage for the custom line item.');
        }
    }

    private static String normalizeCustomHierarchyLevel(String hierarchyLevel) {
        return String.isBlank(hierarchyLevel) ? null : hierarchyLevel.trim().toUpperCase();
    }

    private static String normalizeDataCenter(String dataCenter) {
        return String.isBlank(dataCenter) ? null : dataCenter.trim();
    }

    private static Map<Id, PricebookEntry> ensureQuotePricebookEntries(
        Id quotePricebookId,
        Set<Id> productIds
    ) {
        Map<Id, PricebookEntry> pbeMap = new Map<Id, PricebookEntry>();
        if (quotePricebookId == null || productIds == null || productIds.isEmpty()) {
            return pbeMap;
        }

        for (PricebookEntry pbe : [
            SELECT Id, Product2Id, UnitPrice, IsActive
            FROM PricebookEntry
            WHERE Pricebook2Id = :quotePricebookId
            AND Product2Id IN :productIds
        ]) {
            if (pbe.IsActive != true) {
                pbe.IsActive = true;
                update pbe;
            }
            pbeMap.put(pbe.Product2Id, pbe);
        }

        if (pbeMap.size() == productIds.size()) {
            return pbeMap;
        }

        Id standardPricebookId = getStandardPricebookId();
        for (Id productId : productIds) {
            if (pbeMap.containsKey(productId)) {
                continue;
            }

            PricebookEntry standardPricebookEntry =
                ensurePricebookEntry(standardPricebookId, productId);

            if (quotePricebookId == standardPricebookId) {
                pbeMap.put(productId, standardPricebookEntry);
                continue;
            }

            pbeMap.put(
                productId,
                ensurePricebookEntry(
                    quotePricebookId,
                    productId,
                    standardPricebookEntry.UnitPrice
                )
            );
        }

        return pbeMap;
    }

    private static Id getStandardPricebookId() {
        if (Test.isRunningTest()) {
            return Test.getStandardPricebookId();
        }

        return [
            SELECT Id
            FROM Pricebook2
            WHERE IsStandard = true
            LIMIT 1
        ].Id;
    }

    private static PricebookEntry ensureCustomPricebookEntry(Id quotePricebookId) {
        Product2 customProduct = ensureCustomProduct();
        Id standardPricebookId = getStandardPricebookId();

        PricebookEntry standardPricebookEntry = ensurePricebookEntry(standardPricebookId, customProduct.Id);
        ensureZeroCustomListPrice(standardPricebookEntry);
        if (quotePricebookId == standardPricebookId) {
            return standardPricebookEntry;
        }

        PricebookEntry quotePricebookEntry = ensurePricebookEntry(quotePricebookId, customProduct.Id);
        ensureZeroCustomListPrice(quotePricebookEntry);
        return quotePricebookEntry;
    }

    private static void ensureZeroCustomListPrice(PricebookEntry entry) {
        if (entry == null || entry.UnitPrice == 0) {
            return;
        }

        update new PricebookEntry(
            Id = entry.Id,
            UnitPrice = 0
        );
        entry.UnitPrice = 0;
    }

    private static Product2 ensureCustomProduct() {
        List<Product2> existingProducts = [
            SELECT Id, Name, ProductCode, Family, IsActive, Product_Type__c
            FROM Product2
            WHERE ProductCode = :CUSTOM_PRODUCT_CODE
            LIMIT 1
        ];

        if (!existingProducts.isEmpty()) {
            Product2 customProduct = existingProducts[0];
            if (
                customProduct.Name != CUSTOM_PRODUCT_NAME ||
                customProduct.Family != CUSTOM_PRODUCT_FAMILY ||
                customProduct.Product_Type__c != 'Standalone' ||
                customProduct.IsActive != true
            ) {
                customProduct.Name = CUSTOM_PRODUCT_NAME;
                customProduct.Family = CUSTOM_PRODUCT_FAMILY;
                customProduct.Product_Type__c = 'Standalone';
                customProduct.IsActive = true;
                update customProduct;
            }
            return customProduct;
        }

        Product2 customProduct = new Product2(
            Name = CUSTOM_PRODUCT_NAME,
            ProductCode = CUSTOM_PRODUCT_CODE,
            Family = CUSTOM_PRODUCT_FAMILY,
            Product_Type__c = 'Standalone',
            IsActive = true
        );
        insert customProduct;
        return customProduct;
    }

    private static PricebookEntry ensurePricebookEntry(Id pricebookId, Id productId) {
        return ensurePricebookEntry(pricebookId, productId, 0);
    }

    private static PricebookEntry ensurePricebookEntry(
        Id pricebookId,
        Id productId,
        Decimal defaultUnitPrice
    ) {
        List<PricebookEntry> existingEntries = [
            SELECT Id, Product2Id, IsActive, UnitPrice
            FROM PricebookEntry
            WHERE Pricebook2Id = :pricebookId
                AND Product2Id = :productId
            LIMIT 1
        ];

        if (!existingEntries.isEmpty()) {
            PricebookEntry existingEntry = existingEntries[0];
            if (existingEntry.IsActive != true) {
                existingEntry.IsActive = true;
                update existingEntry;
            }
            return existingEntry;
        }

        PricebookEntry newEntry = new PricebookEntry(
            Pricebook2Id = pricebookId,
            Product2Id = productId,
            UnitPrice = defaultUnitPrice,
            IsActive = true,
            UseStandardPrice = false
        );
        insert newEntry;
        return newEntry;
    }

    public class Wrapper {
        @AuraEnabled public String productId { get; set; }
        @AuraEnabled public String bundleProductId { get; set; }
        @AuraEnabled public Decimal quantity { get; set; }
        @AuraEnabled public Decimal contractPeriod { get; set; }
        @AuraEnabled public String dataCenter { get; set; }
        @AuraEnabled public Boolean isCustom { get; set; }
        @AuraEnabled public String customName { get; set; }
        @AuraEnabled public String description { get; set; }
        @AuraEnabled public String customHierarchyLevel { get; set; }
        @AuraEnabled public String customHierarchyValue { get; set; }
        @AuraEnabled public String customL2Value { get; set; }
        @AuraEnabled public String customL3Value { get; set; }
        @AuraEnabled public String customL4Value { get; set; }
        @AuraEnabled public Decimal unitPrice { get; set; }
        @AuraEnabled public Decimal vendorCost { get; set; }
        @AuraEnabled public Decimal markupPercent { get; set; }
        @AuraEnabled public String costType { get; set; }
        @AuraEnabled public Boolean hasSupportingDocument { get; set; }
    }
}