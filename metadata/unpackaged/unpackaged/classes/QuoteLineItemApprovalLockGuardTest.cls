@IsTest
private class QuoteLineItemApprovalLockGuardTest {
    @IsTest
    static void pendingApprovalQuoteBlocksLineValueInsertUpdateAndDelete() {
        Quote quoteRecord = createQuoteWithPricebook();
        PricebookEntry pricebookEntry = [
            SELECT Id, Product2Id
            FROM PricebookEntry
            WHERE Pricebook2Id = :quoteRecord.Pricebook2Id
            LIMIT 1
        ];
        QuoteLineItem existingLine = new QuoteLineItem(
            QuoteId = quoteRecord.Id,
            Product2Id = pricebookEntry.Product2Id,
            PricebookEntryId = pricebookEntry.Id,
            Quantity = 1,
            UnitPrice = 100
        );
        insert existingLine;

        update new Quote(
            Id = quoteRecord.Id,
            Approval_Status__c = 'Pending Approval'
        );

        QuoteLineItem newLine = new QuoteLineItem(
            QuoteId = quoteRecord.Id,
            Product2Id = pricebookEntry.Product2Id,
            PricebookEntryId = pricebookEntry.Id,
            Quantity = 1,
            UnitPrice = 100
        );

        assertDmlBlocked(newLine, 'Insert should be blocked while quote is pending approval.');

        existingLine.Quantity = 2;
        assertDmlBlocked(existingLine, 'Value update should be blocked while quote is pending approval.');

        Database.DeleteResult deleteResult = Database.delete(existingLine, false);
        System.assertEquals(false, deleteResult.isSuccess(), 'Delete should be blocked while quote is pending approval.');
        System.assert(
            deleteResult.getErrors()[0].getMessage().contains('pending approval'),
            'Delete error should explain the pending approval lock.'
        );
    }

    @IsTest
    static void pendingApprovalQuoteAllowsNonValueLineUpdate() {
        Quote quoteRecord = createQuoteWithPricebook();
        PricebookEntry pricebookEntry = [
            SELECT Id, Product2Id
            FROM PricebookEntry
            WHERE Pricebook2Id = :quoteRecord.Pricebook2Id
            LIMIT 1
        ];
        QuoteLineItem existingLine = new QuoteLineItem(
            QuoteId = quoteRecord.Id,
            Product2Id = pricebookEntry.Product2Id,
            PricebookEntryId = pricebookEntry.Id,
            Quantity = 1,
            UnitPrice = 100
        );
        insert existingLine;

        update new Quote(
            Id = quoteRecord.Id,
            Approval_Status__c = 'Pending Approval'
        );

        existingLine.Description = 'Non-value note while approval is pending';
        Database.SaveResult updateResult = Database.update(existingLine, false);

        System.assertEquals(true, updateResult.isSuccess(), getErrors(updateResult));
    }

    @IsTest
    static void draftQuoteAllowsLineChanges() {
        Quote quoteRecord = createQuoteWithPricebook();
        PricebookEntry pricebookEntry = [
            SELECT Id, Product2Id
            FROM PricebookEntry
            WHERE Pricebook2Id = :quoteRecord.Pricebook2Id
            LIMIT 1
        ];

        QuoteLineItem line = new QuoteLineItem(
            QuoteId = quoteRecord.Id,
            Product2Id = pricebookEntry.Product2Id,
            PricebookEntryId = pricebookEntry.Id,
            Quantity = 1,
            UnitPrice = 100
        );
        insert line;

        line.Quantity = 2;
        update line;
        delete line;

        System.assertEquals(
            0,
            [SELECT COUNT() FROM QuoteLineItem WHERE QuoteId = :quoteRecord.Id],
            'Draft quote should still allow normal line changes.'
        );
    }

    private static void assertDmlBlocked(SObject record, String assertionMessage) {
        Database.SaveResult saveResult = Database.insert(record, false);
        if (record.Id != null) {
            saveResult = Database.update(record, false);
        }

        System.assertEquals(false, saveResult.isSuccess(), assertionMessage);
        System.assert(
            saveResult.getErrors()[0].getMessage().contains('pending approval'),
            'Error should explain the pending approval lock.'
        );
    }

    private static String getErrors(Database.SaveResult result) {
        List<String> messages = new List<String>();
        for (Database.Error error : result.getErrors()) {
            messages.add(error.getMessage());
        }
        return String.join(messages, '; ');
    }

    private static Quote createQuoteWithPricebook() {
        Product2 product = new Product2(
            Name = 'Approval Lock Product',
            IsActive = true
        );
        insert product;

        Id standardPricebookId = Test.getStandardPricebookId();
        insert new PricebookEntry(
            Pricebook2Id = standardPricebookId,
            Product2Id = product.Id,
            UnitPrice = 100,
            IsActive = true
        );

        Account account = new Account(
            Name = 'Approval Lock Account',
            BillingStreet = '1 Test Street',
            BillingCity = 'Bengaluru',
            BillingState = 'Karnataka',
            BillingPostalCode = '560001',
            BillingCountry = 'India',
            ShippingStreet = '1 Test Street',
            ShippingCity = 'Bengaluru',
            ShippingState = 'Karnataka',
            ShippingPostalCode = '560001',
            ShippingCountry = 'India'
        );
        insert account;

        Contact contact = new Contact(
            FirstName = 'Approval',
            LastName = 'Lock',
            Email = 'approval.lock@example.com',
            Phone = '9999999999',
            Title = 'Approver',
            Role__c = 'Signatory',
            AccountId = account.Id
        );
        insert contact;

        Opportunity opportunity = new Opportunity(
            Name = 'Approval Lock Opportunity',
            AccountId = account.Id,
            Primary_Contact__c = contact.Id,
            StageName = 'Prospecting',
            CloseDate = Date.today().addDays(30),
            Expected_MRR__c = 0,
            Net_New_MRR__c = 0
        );
        insert opportunity;

        Quote quoteRecord = new Quote(
            Name = 'Approval Lock Quote',
            OpportunityId = opportunity.Id,
            Pricebook2Id = standardPricebookId,
            ExpirationDate = Date.today().addDays(30)
        );
        insert quoteRecord;
        return quoteRecord;
    }
}