@IsTest
private class BundleProductControllerTest {
    @TestSetup
    static void setupData() {
        Product2 bundle = new Product2(
            Name = 'Bundle Controller Test Bundle',
            Product_Type__c = 'Bundle',
            IsActive = true
        );
        insert bundle;

        Product2 child = new Product2(
            Name = 'Bundle Controller Test Child',
            Product_Type__c = 'Standalone',
            Parent_Product__c = bundle.Id,
            IsActive = true
        );
        insert child;

        insert new PricebookEntry(
            Pricebook2Id = Test.getStandardPricebookId(),
            Product2Id = child.Id,
            UnitPrice = 125,
            IsActive = true
        );

        Account account = new Account(
            Name = 'Bundle Controller Test Account',
            Phone = '4165550100',
            BillingStreet = '1 Test Street',
            BillingCity = 'Toronto',
            BillingState = 'Ontario',
            BillingPostalCode = 'M5V 1A1',
            BillingCountry = 'Canada',
            ShippingStreet = '1 Test Street',
            ShippingCity = 'Toronto',
            ShippingState = 'Ontario',
            ShippingPostalCode = 'M5V 1A1',
            ShippingCountry = 'Canada'
        );
        insert account;

        Contact contact = new Contact(
            FirstName = 'Bundle',
            LastName = 'Controller',
            Title = 'Director',
            AccountId = account.Id,
            Email = 'bundle.controller.test@example.com',
            Phone = '4165550101',
            Role__c = 'Signatory'
        );
        insert contact;

        Opportunity opportunity = new Opportunity(
            Name = 'Bundle Controller Test Opportunity',
            AccountId = account.Id,
            Primary_Contact__c = contact.Id,
            StageName = 'Identify',
            CloseDate = Date.today().addDays(30),
            Expected_MRR__c = 0,
            Net_New_MRR__c = 0
        );
        insert opportunity;

        insert new Quote(
            Name = 'Bundle Controller Test Quote',
            OpportunityId = opportunity.Id,
            Pricebook2Id = Test.getStandardPricebookId(),
            ExpirationDate = Date.today().addDays(30)
        );

        insert new Discount_Matrix__c(
            Name = 'Bundle Controller Test Discount',
            Min_Contract_Months__c = 1,
            Max_Contract_Months__c = 12,
            Discount__c = 5
        );

        insert new Discount_Matrix__c(
            Name = 'Bundle Controller Test Open End Discount',
            Min_Contract_Months__c = 25,
            Max_Contract_Months__c = null,
            Discount__c = 7
        );
    }

    @IsTest
    static void returnsBundleAndChildProducts() {
        Product2 bundle = [SELECT Id FROM Product2 WHERE Name = 'Bundle Controller Test Bundle' LIMIT 1];

        Test.startTest();
        List<Product2> bundles = BundleProductController.getBundleProducts();
        List<Product2> children = BundleProductController.getChildProducts(bundle.Id);
        Test.stopTest();

        System.assertEquals(false, bundles.isEmpty(), 'Expected active bundle products.');
        System.assertEquals(1, children.size(), 'Expected one active child product.');
    }

    @IsTest
    static void createsCatalogQuoteLineItem() {
        Quote quote = [SELECT Id FROM Quote WHERE Name = 'Bundle Controller Test Quote' LIMIT 1];
        Product2 bundle = [SELECT Id FROM Product2 WHERE Name = 'Bundle Controller Test Bundle' LIMIT 1];
        Product2 child = [SELECT Id FROM Product2 WHERE Name = 'Bundle Controller Test Child' LIMIT 1];

        BundleProductController.Wrapper item = new BundleProductController.Wrapper();
        item.productId = child.Id;
        item.bundleProductId = bundle.Id;
        item.quantity = 2;
        item.contractPeriod = 12;
        item.dataCenter = 'Lon1';

        Test.startTest();
        BundleProductController.createQuoteLineItems(quote.Id, new List<BundleProductController.Wrapper>{ item });
        Test.stopTest();

        QuoteLineItem line = [
            SELECT Quantity, UnitPrice, Bundle_Product__c, Contract_Period__c, Discount, Data_Center__c
            FROM QuoteLineItem
            WHERE QuoteId = :quote.Id
            LIMIT 1
        ];
        System.assertEquals(2, line.Quantity);
        System.assertEquals(125, line.UnitPrice);
        System.assertEquals(bundle.Id, line.Bundle_Product__c);
        System.assertEquals(12, line.Contract_Period__c);
        System.assertEquals(5, line.Discount);
        System.assertEquals('Lon1', line.Data_Center__c);
    }

    @IsTest
    static void createsCatalogQuoteLineItemWithOpenEndedDiscount() {
        Quote quote = [SELECT Id FROM Quote WHERE Name = 'Bundle Controller Test Quote' LIMIT 1];
        Product2 child = [SELECT Id FROM Product2 WHERE Name = 'Bundle Controller Test Child' LIMIT 1];

        BundleProductController.Wrapper item = new BundleProductController.Wrapper();
        item.productId = child.Id;
        item.quantity = 1;
        item.contractPeriod = 27;

        Test.startTest();
        BundleProductController.createQuoteLineItems(quote.Id, new List<BundleProductController.Wrapper>{ item });
        Test.stopTest();

        QuoteLineItem line = [
            SELECT Contract_Period__c, Discount
            FROM QuoteLineItem
            WHERE QuoteId = :quote.Id
            LIMIT 1
        ];
        System.assertEquals(27, line.Contract_Period__c);
        System.assertEquals(7, line.Discount);
    }

    @IsTest
    static void createsMissingPricebookEntryForCatalogProduct() {
        Quote quote = [SELECT Id FROM Quote WHERE Name = 'Bundle Controller Test Quote' LIMIT 1];
        Product2 productWithoutPricebookEntry = new Product2(
            Name = 'Bundle Controller Test Missing PBE Product',
            Product_Type__c = 'Standalone',
            IsActive = true
        );
        insert productWithoutPricebookEntry;

        BundleProductController.Wrapper item = new BundleProductController.Wrapper();
        item.productId = productWithoutPricebookEntry.Id;
        item.quantity = 1;
        item.contractPeriod = 12;

        Test.startTest();
        BundleProductController.createQuoteLineItems(quote.Id, new List<BundleProductController.Wrapper>{ item });
        Test.stopTest();

        QuoteLineItem line = [
            SELECT PricebookEntryId, UnitPrice, Discount
            FROM QuoteLineItem
            WHERE QuoteId = :quote.Id
                AND Product2Id = :productWithoutPricebookEntry.Id
            LIMIT 1
        ];
        System.assertNotEquals(null, line.PricebookEntryId);
        System.assertEquals(0, line.UnitPrice);
        System.assertEquals(5, line.Discount);
    }

    @IsTest
    static void createsCustomQuoteLineItem() {
        Quote quote = [SELECT Id FROM Quote WHERE Name = 'Bundle Controller Test Quote' LIMIT 1];

        BundleProductController.Wrapper item = new BundleProductController.Wrapper();
        item.quantity = 1;
        item.contractPeriod = 6;
        item.isCustom = true;
        item.description = 'Custom firewall review';
        item.customHierarchyLevel = 'L2';
        item.customL2Value = 'Security';
        item.vendorCost = 100;
        item.markupPercent = 25;
        item.costType = 'One Time';
        item.hasSupportingDocument = true;

        Test.startTest();
        BundleProductController.createQuoteLineItems(quote.Id, new List<BundleProductController.Wrapper>{ item });
        Test.stopTest();

        QuoteLineItem line = [
            SELECT Quantity, UnitPrice, Discount, Is_Custom_Line_Item__c,
                Custom_Product_Description__c, Vendor_Cost__c, Markup_Percent__c, Cost_Type__c
            FROM QuoteLineItem
            WHERE QuoteId = :quote.Id
            LIMIT 1
        ];
        Quote updatedQuote = [SELECT Custom_Item_Review_Required__c FROM Quote WHERE Id = :quote.Id];

        System.assertEquals(1, line.Quantity);
        System.assertEquals(125, line.UnitPrice);
        System.assertEquals(5, line.Discount);
        System.assertEquals(true, line.Is_Custom_Line_Item__c);
        System.assertEquals('Custom firewall review', line.Custom_Product_Description__c);
        System.assertEquals(100, line.Vendor_Cost__c);
        System.assertEquals(25, line.Markup_Percent__c);
        System.assertEquals('One Time', line.Cost_Type__c);
        System.assertEquals(true, updatedQuote.Custom_Item_Review_Required__c);
    }

    @IsTest
    static void clearsFreeTextBillingStateBeforeLineInsert() {
        Quote quote = [SELECT Id FROM Quote WHERE Name = 'Bundle Controller Test Quote' LIMIT 1];

        Test.startTest();
        BundleProductController.normalizeQuoteBillingState(new Quote(
            Id = quote.Id,
            BillingState = 'Invalid Free Text State'
        ));
        Test.stopTest();

        Quote updatedQuote = [SELECT BillingState FROM Quote WHERE Id = :quote.Id];
        System.assertEquals(null, updatedQuote.BillingState);
    }

    @IsTest
    static void rejectsInvalidRequests() {
        Quote quote = [SELECT Id FROM Quote WHERE Name = 'Bundle Controller Test Quote' LIMIT 1];

        try {
            BundleProductController.createQuoteLineItems(null, new List<BundleProductController.Wrapper>());
            System.assert(false, 'Expected missing quote id to be rejected.');
        } catch (AuraHandledException e) {
            System.assertNotEquals(null, e.getMessage());
        }

        try {
            BundleProductController.createQuoteLineItems(quote.Id, new List<BundleProductController.Wrapper>());
            System.assert(false, 'Expected empty item list to be rejected.');
        } catch (AuraHandledException e) {
            System.assertNotEquals(null, e.getMessage());
        }

        BundleProductController.Wrapper missingTermItem = new BundleProductController.Wrapper();
        missingTermItem.quantity = 1;
        missingTermItem.contractPeriod = 0;

        try {
            BundleProductController.createQuoteLineItems(
                quote.Id,
                new List<BundleProductController.Wrapper>{ missingTermItem }
            );
            System.assert(false, 'Expected missing contract term to be rejected.');
        } catch (AuraHandledException e) {
            System.assertNotEquals(null, e.getMessage());
        }

        BundleProductController.Wrapper invalidCustomItem = new BundleProductController.Wrapper();
        invalidCustomItem.quantity = 1;
        invalidCustomItem.contractPeriod = 6;
        invalidCustomItem.isCustom = true;
        invalidCustomItem.customHierarchyLevel = 'L9';
        invalidCustomItem.vendorCost = 100;
        invalidCustomItem.markupPercent = 25;
        invalidCustomItem.hasSupportingDocument = true;

        try {
            BundleProductController.createQuoteLineItems(
                quote.Id,
                new List<BundleProductController.Wrapper>{ invalidCustomItem }
            );
            System.assert(false, 'Expected invalid custom hierarchy to be rejected.');
        } catch (AuraHandledException e) {
            System.assertNotEquals(null, e.getMessage());
        }
    }
}