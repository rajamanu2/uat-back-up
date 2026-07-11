@isTest
private class QuoteLineItemsControllerTest {

    @TestSetup
    static void setupTestData() {
        // Bundle parent product (not added to quote directly)
        Product2 bundleProduct = new Product2(
            Name = 'Test Bundle',
            IsActive = true
        );
        insert bundleProduct;

        // Child products belonging to the bundle
        Product2 childProduct1 = new Product2(
            Name = 'Bundle Child 1',
            IsActive = true,
            Parent_Product__c = bundleProduct.Id
        );
        Product2 childProduct2 = new Product2(
            Name = 'Bundle Child 2',
            IsActive = true,
            Parent_Product__c = bundleProduct.Id
        );

        // Standalone product (no parent)
        Product2 standaloneProduct = new Product2(
            Name = 'Standalone Product',
            IsActive = true
        );

        // Product is available in bundle configuration, but can still be added
        // from Browse Catalog as a standalone quote line.
        Product2 standaloneCatalogChildProduct = new Product2(
            Name = 'Standalone Catalog Child Product',
            IsActive = true,
            Parent_Product__c = bundleProduct.Id
        );

        insert new List<Product2>{
            childProduct1,
            childProduct2,
            standaloneProduct,
            standaloneCatalogChildProduct
        };

        // Pricebook entries
        Id stdPricebookId = Test.getStandardPricebookId();
        List<PricebookEntry> pbes = new List<PricebookEntry>{
            new PricebookEntry(Product2Id = childProduct1.Id, Pricebook2Id = stdPricebookId, UnitPrice = 100, IsActive = true),
            new PricebookEntry(Product2Id = childProduct2.Id, Pricebook2Id = stdPricebookId, UnitPrice = 200, IsActive = true),
            new PricebookEntry(Product2Id = standaloneProduct.Id, Pricebook2Id = stdPricebookId, UnitPrice = 50, IsActive = true),
            new PricebookEntry(Product2Id = standaloneCatalogChildProduct.Id, Pricebook2Id = stdPricebookId, UnitPrice = 75, IsActive = true)
        };
        insert pbes;

        // Opportunity (required for Quote)
        Opportunity opp = new Opportunity(
            Name = 'Test Opportunity',
            StageName = 'Prospecting',
            CloseDate = Date.today().addDays(30),
            Expected_MRR__c = 1000,
            Net_New_MRR__c = 500
            //Total_NRC__c = 200
        );
        insert opp;

        // Quote
        Quote testQuote = new Quote(
            Name = 'Test Quote',
            OpportunityId = opp.Id,
            Pricebook2Id = stdPricebookId
        );
        insert testQuote;

        // Quote Line Items
        List<QuoteLineItem> lineItems = new List<QuoteLineItem>{
            new QuoteLineItem(
                QuoteId = testQuote.Id,
                Product2Id = childProduct1.Id,
                PricebookEntryId = pbes[0].Id,
                Quantity = 1,
                UnitPrice = 100,
                Bundle_Product__c = bundleProduct.Id
            ),
            new QuoteLineItem(
                QuoteId = testQuote.Id,
                Product2Id = childProduct2.Id,
                PricebookEntryId = pbes[1].Id,
                Quantity = 2,
                UnitPrice = 250,
                Discount = 10,
                Bundle_Product__c = bundleProduct.Id
            ),
            new QuoteLineItem(
                QuoteId = testQuote.Id,
                Product2Id = standaloneProduct.Id,
                PricebookEntryId = pbes[2].Id,
                Quantity = 3,
                UnitPrice = 50
            ),
            new QuoteLineItem(
                QuoteId = testQuote.Id,
                Product2Id = standaloneCatalogChildProduct.Id,
                PricebookEntryId = pbes[3].Id,
                Quantity = 1,
                UnitPrice = 75
            )
        };
        insert lineItems;
    }

    static Quote getTestQuote() {
        return [SELECT Id FROM Quote WHERE Name = 'Test Quote' LIMIT 1];
    }

    @isTest
    static void testGetQuoteLineItems_withBundleAndStandalone() {
        Quote q = getTestQuote();

        Test.startTest();
        List<QuoteLineItemsController.QuoteLineWrapper> results =
            QuoteLineItemsController.getQuoteLineItems(q.Id);
        Test.stopTest();

        // Should have 3 top-level entries: 1 bundle group + 2 standalone rows
        System.assertEquals(3, results.size(), 'Expected 1 bundle + 2 standalone rows');

        // Find the bundle
        QuoteLineItemsController.QuoteLineWrapper bundle;
        QuoteLineItemsController.QuoteLineWrapper standalone;
        QuoteLineItemsController.QuoteLineWrapper catalogChildStandalone;
        for (QuoteLineItemsController.QuoteLineWrapper w : results) {
            if (w.isBundle) bundle = w;
            else if (w.productName == 'Standalone Product') standalone = w;
            else if (w.productName == 'Standalone Catalog Child Product') catalogChildStandalone = w;
        }

        System.assertNotEquals(null, bundle, 'Bundle wrapper should exist');
        System.assertEquals('Test Bundle', bundle.bundleProductName);
        System.assertEquals(2, bundle.children.size(), 'Bundle should have 2 children');
        System.assertEquals(null, bundle.lineItem, 'Bundle header has no lineItem');

        System.assertNotEquals(null, standalone, 'Standalone wrapper should exist');
        System.assertEquals('Standalone Product', standalone.productName);
        System.assertEquals(false, standalone.isBundle);
        System.assertNotEquals(null, standalone.lineItem);

        System.assertNotEquals(
            null,
            catalogChildStandalone,
            'A Browse Catalog standalone add must remain top-level even when the product has bundle setup.'
        );
        System.assertEquals(false, catalogChildStandalone.isBundle);
        System.assertEquals(null, catalogChildStandalone.lineItem.Bundle_Product__c);
    }

    @isTest
    static void testGetQuoteLineItems_emptyQuote() {
        // Create a quote with no line items
        Opportunity opp = [SELECT Id FROM Opportunity LIMIT 1];
        Quote emptyQuote = new Quote(
            Name = 'Empty Quote',
            OpportunityId = opp.Id,
            Pricebook2Id = Test.getStandardPricebookId()
        );
        insert emptyQuote;

        Test.startTest();
        List<QuoteLineItemsController.QuoteLineWrapper> results =
            QuoteLineItemsController.getQuoteLineItems(emptyQuote.Id);
        Test.stopTest();

        System.assertEquals(0, results.size(), 'Empty quote should return no wrappers');
    }

    @isTest
    static void testUpdateQuoteLineItems() {
        Quote q = getTestQuote();
        QuoteLineItem qli = [
            SELECT Id, Quantity, UnitPrice
            FROM QuoteLineItem
            WHERE QuoteId = :q.Id AND Product2.Parent_Product__c = null
            LIMIT 1
        ];

        qli.Quantity = 10;
        qli.UnitPrice = 75;

        Test.startTest();
        QuoteLineItemsController.updateQuoteLineItems(new List<QuoteLineItem>{ qli });
        Test.stopTest();

        QuoteLineItem updated = [SELECT Quantity, UnitPrice FROM QuoteLineItem WHERE Id = :qli.Id];
        System.assertEquals(10, updated.Quantity);
        System.assertEquals(75, updated.UnitPrice);
    }

    @isTest
    static void testManualSalesPriceIsNotOverwrittenByTermFormula() {
        Quote q = getTestQuote();
        QuoteLineItem qli = [
            SELECT Id
            FROM QuoteLineItem
            WHERE QuoteId = :q.Id AND Product2.Parent_Product__c = null
            LIMIT 1
        ];

        update new QuoteLineItem(
            Id = qli.Id,
            Contract_Period__c = 12
        );

        Test.startTest();
        QuoteLineItemsController.updateQuoteLineItems(new List<QuoteLineItem>{
            new QuoteLineItem(
                Id = qli.Id,
                UnitPrice = 75
            )
        });
        Test.stopTest();

        QuoteLineItem updated = [
            SELECT UnitPrice, Contract_Period__c
            FROM QuoteLineItem
            WHERE Id = :qli.Id
        ];
        System.assertEquals(12, updated.Contract_Period__c);
        System.assertEquals(75, updated.UnitPrice, 'Manual Sales Price should not be reset to List Price x Term.');
    }

    @isTest
    static void testUpdateQuoteLineItems_emptyList() {
        Test.startTest();
        QuoteLineItemsController.updateQuoteLineItems(null);
        QuoteLineItemsController.updateQuoteLineItems(new List<QuoteLineItem>());
        Test.stopTest();
        // No exception = pass
    }

    @isTest
    static void testDeleteQuoteLineItems() {
        Quote q = getTestQuote();
        QuoteLineItem qli = [
            SELECT Id
            FROM QuoteLineItem
            WHERE QuoteId = :q.Id AND Product2.Parent_Product__c = null
            LIMIT 1
        ];
        Id qliId = qli.Id;

        Test.startTest();
        QuoteLineItemsController.deleteQuoteLineItems(new List<Id>{ qliId });
        Test.stopTest();

        List<QuoteLineItem> remaining = [SELECT Id FROM QuoteLineItem WHERE Id = :qliId];
        System.assertEquals(0, remaining.size(), 'Record should be deleted');
    }

    @isTest
    static void testDeleteQuoteLineItems_emptyList() {
        Test.startTest();
        QuoteLineItemsController.deleteQuoteLineItems(null);
        QuoteLineItemsController.deleteQuoteLineItems(new List<Id>());
        Test.stopTest();
        // No exception = pass
    }

    @isTest
    static void testGetRevenueTypeOptions() {
        Test.startTest();
        List<Map<String, String>> options =
            QuoteLineItemsController.getRevenueTypeOptions();
        Test.stopTest();

        // Should return at least an empty list (field exists), not null
        System.assertNotEquals(null, options, 'Should return a list');
        // If picklist has values, each entry should have label and value keys
        for (Map<String, String> opt : options) {
            System.assert(opt.containsKey('label'), 'Each option should have a label');
            System.assert(opt.containsKey('value'), 'Each option should have a value');
        }
    }
}