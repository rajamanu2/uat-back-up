@IsTest
private class QuoteApprovalAssignedEmailControllerTest {
    @IsTest
    static void buildsEmailTemplateDataFromQuote() {
        Id pricebookId = Test.getStandardPricebookId();

        Account account = new Account(
            Name = 'Approval Email Account',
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
            FirstName = 'Approval',
            LastName = 'Contact',
            AccountId = account.Id,
            Email = 'approval.assigned@example.com',
            Phone = '4165550100',
            Role__c = 'Signatory',
            Title = 'Approval Tester'
        );
        insert contact;

        Opportunity opportunity = new Opportunity(
            Name = 'Approval Email Opportunity',
            AccountId = account.Id,
            Primary_Contact__c = contact.Id,
            Rogers_Opp_ID__c = 'ROGERS-ASSIGNED-EMAIL',
            StageName = 'Identify',
            CloseDate = Date.today().addDays(30)
        );
        insert opportunity;

        Quote quoteRecord = new Quote(
            Name = 'Approval Email Quote',
            OpportunityId = opportunity.Id,
            Pricebook2Id = pricebookId,
            Status = 'Draft'
        );
        insert quoteRecord;

        Product2 product = new Product2(Name = 'Email Test Product', IsActive = true);
        insert product;

        PricebookEntry pricebookEntry = new PricebookEntry(
            Pricebook2Id = pricebookId,
            Product2Id = product.Id,
            UnitPrice = 60,
            IsActive = true
        );
        insert pricebookEntry;

        QuoteLineItem line = new QuoteLineItem(
            QuoteId = quoteRecord.Id,
            PricebookEntryId = pricebookEntry.Id,
            Quantity = 2,
            UnitPrice = 100,
            Contract_Period__c = 1,
            TCV__c = 200,
            Custom_L3_Category__c = 'Test L3'
        );
        insert line;

        QuoteLineItem duplicateProductLine = new QuoteLineItem(
            QuoteId = quoteRecord.Id,
            PricebookEntryId = pricebookEntry.Id,
            Quantity = 2,
            UnitPrice = 120,
            Contract_Period__c = 1,
            TCV__c = 240,
            Custom_L3_Category__c = 'Test L3'
        );
        insert duplicateProductLine;

        QuoteApprovalAssignedEmailController controller = new QuoteApprovalAssignedEmailController();
        controller.quoteId = quoteRecord.Id;

        System.assertEquals('Approval Email Quote', controller.getQuoteName());
        System.assertEquals(quoteRecord.Id, controller.getQuoteRecord().Id);
        System.assertNotEquals(null, controller.getQuoteNumber());
        System.assertEquals(UserInfo.getName(), controller.getAccountOwnerName());
        controller.getQuoteOwnerName();
        System.assert(controller.getOpportunityName().contains('Approval Email Opportunity'));
        System.assertEquals('ROGERS-ASSIGNED-EMAIL', controller.getOpportunityNumber());
        System.assertEquals(null, controller.getRegion());
        System.assert(controller.getApprovalUrl().contains('c__quoteApprovalHistory'));
        System.assert(controller.getApprovalUrl().contains(String.valueOf(quoteRecord.Id)));
        System.assertEquals(2, controller.getLineRows().size());
        System.assertEquals('Email Test Product', controller.getLineRows()[0].productName);
        System.assertEquals(1, controller.getSummaryRows().size());
        System.assertEquals('Test L3', controller.getSummaryRows()[0].category);
        System.assertEquals(440, controller.getSummaryRows()[0].totalTcv);
        System.assertEquals(440, controller.getSummaryRows()[0].netTcv);

        QuoteLineItem calculatedLine = (QuoteLineItem) JSON.deserialize(
            '{"attributes":{"type":"QuoteLineItem"},"Total_Price__c":7994.25,"Net_TCV__c":7994.25,"Margin__c":-0.0526}',
            QuoteLineItem.class
        );
        QuoteApprovalAssignedEmailController.SummaryRow calculatedRow =
            new QuoteApprovalAssignedEmailController.SummaryRow('Calculated');
        calculatedRow.addLine(calculatedLine);
        System.assertEquals('Calculated', calculatedRow.category);
        System.assertEquals(7994.25, calculatedRow.totalTcv);
        System.assertEquals(7994.25, calculatedRow.netTcv);
        System.assertEquals(-5.26, calculatedRow.marginPercent);
        System.assertEquals(-420.49755, calculatedRow.marginAmount);
    }

    @IsTest
    static void handlesBlankQuoteId() {
        QuoteApprovalAssignedEmailController controller = new QuoteApprovalAssignedEmailController();

        System.assertEquals(null, controller.getApprovalUrl());
        System.assertEquals(false, controller.getHasQuoteLines());
        System.assertEquals(null, controller.getQuoteRecord());
        System.assertEquals(null, controller.getQuoteNumber());
        System.assertEquals(null, controller.getQuoteName());
        System.assertEquals(null, controller.getAccountOwnerName());
        System.assertEquals(null, controller.getQuoteOwnerName());
        System.assertEquals(null, controller.getOpportunityName());
        System.assertEquals(null, controller.getOpportunityNumber());
        System.assertEquals(null, controller.getRegion());
        System.assertEquals(0, controller.getLineRows().size());
        System.assertEquals(0, controller.getSummaryRows().size());
    }
}