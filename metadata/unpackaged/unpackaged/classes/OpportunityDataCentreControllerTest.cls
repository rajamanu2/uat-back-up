@IsTest
private class OpportunityDataCentreControllerTest {
    @IsTest
    static void returnsDataCentreSummaryForSyncedQuote() {
        Account account = new Account(Name = 'Data Centre Summary Account');
        insert account;
        insert new Contact(
            LastName = 'Data Centre Contact',
            AccountId = account.Id,
            Email = 'data.centre.test@example.com'
        );

        Opportunity opportunity = new Opportunity(
            Name = 'Data Centre Summary Opportunity',
            AccountId = account.Id,
            StageName = 'Prospecting',
            CloseDate = Date.today().addDays(30),
            Expected_MRR__c = 0,
            Net_New_MRR__c = 0
            //Total_NRC__c = 0
        );
        insert opportunity;

        Id pricebookId = Test.getStandardPricebookId();
        Product2 cabinetProduct = new Product2(
            Name = 'Test Cabinet Product',
            IsActive = true
        );
        Product2 kvaProduct = new Product2(
            Name = 'Server Co-location London - 1kVA',
            IsActive = true
        );
        insert new List<Product2>{ cabinetProduct, kvaProduct };

        PricebookEntry cabinetEntry = new PricebookEntry(
            Pricebook2Id = pricebookId,
            Product2Id = cabinetProduct.Id,
            UnitPrice = 100,
            IsActive = true
        );
        PricebookEntry kvaEntry = new PricebookEntry(
            Pricebook2Id = pricebookId,
            Product2Id = kvaProduct.Id,
            UnitPrice = 200,
            IsActive = true
        );
        insert new List<PricebookEntry>{ cabinetEntry, kvaEntry };

        Quote quote = new Quote(
            Name = 'Data Centre Summary Quote',
            OpportunityId = opportunity.Id,
            Pricebook2Id = pricebookId,
            ExpirationDate = Date.today().addDays(30)
        );
        insert quote;

        String dataCentre = QuoteLineItem.Data_Center__c.getDescribe()
            .getPicklistValues()[0]
            .getValue();

        insert new List<QuoteLineItem>{
            new QuoteLineItem(
                QuoteId = quote.Id,
                PricebookEntryId = cabinetEntry.Id,
                Quantity = 2,
                UnitPrice = 100,
                Data_Center__c = dataCentre
            ),
            new QuoteLineItem(
                QuoteId = quote.Id,
                PricebookEntryId = kvaEntry.Id,
                Quantity = 3,
                UnitPrice = 200,
                Data_Center__c = dataCentre
            )
        };

        opportunity.SyncedQuoteId = quote.Id;
        update opportunity;

        Test.startTest();
        OpportunityDataCentreController.Summary summary =
            OpportunityDataCentreController.getDataCentreSummary(opportunity.Id);
        OpportunityDataCentreController.Summary nullSummary =
            OpportunityDataCentreController.getDataCentreSummary(null);
        Test.stopTest();

        System.assertEquals(quote.Id, summary.quoteId);
        System.assertEquals(1, summary.rows.size());
        System.assertEquals(dataCentre, summary.rows[0].dataCentre);
        System.assertEquals(2, summary.rows[0].cabinets);
        System.assertEquals(3, summary.rows[0].kva);
        System.assertEquals(600, summary.rows[0].kvaPrice);
        System.assertEquals('Opportunity was not found.', nullSummary.message);
    }

    @IsTest
    static void returnsMessageWhenNoSyncedQuoteExists() {
        Opportunity opportunity = new Opportunity(
            Name = 'No Synced Quote Opportunity',
            StageName = 'Prospecting',
            CloseDate = Date.today().addDays(30),
            Expected_MRR__c = 0,
            Net_New_MRR__c = 0
            //Total_NRC__c = 0
        );
        insert opportunity;

        Test.startTest();
        OpportunityDataCentreController.Summary summary =
            OpportunityDataCentreController.getDataCentreSummary(opportunity.Id);
        Test.stopTest();

        System.assertEquals('No synced quote found for this opportunity.', summary.message);
    }
}