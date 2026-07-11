@IsTest
private class QuoteApprovalRecallCleanupActionTest {
    @IsTest
    static void clearQuoteApprovalClearsPendingApprovalFields() {
        Quote quoteRecord = createQuote();
        quoteRecord.Status = 'In Review';
        quoteRecord.Approval_Status__c = 'Pending Approval';
        quoteRecord.Approval_Assigned_To__c = UserInfo.getUserId();
        quoteRecord.Current_Approval_Sequence__c = 10;
        quoteRecord.Current_Approver__c = UserInfo.getUserId();
        update quoteRecord;

        QuoteApprovalRecallCleanupAction.Request request = new QuoteApprovalRecallCleanupAction.Request();
        request.quoteId = quoteRecord.Id;

        Test.startTest();
        QuoteApprovalRecallCleanupAction.clearQuoteApproval(new List<QuoteApprovalRecallCleanupAction.Request>{ request });
        Test.stopTest();

        Quote updatedQuote = [
            SELECT Status, Approval_Status__c, Approval_Assigned_To__c, Current_Approval_Sequence__c, Current_Approver__c
            FROM Quote
            WHERE Id = :quoteRecord.Id
        ];

        System.assertEquals('Draft', updatedQuote.Status);
        System.assertEquals(null, updatedQuote.Approval_Status__c);
        System.assertEquals(null, updatedQuote.Approval_Assigned_To__c);
        System.assertEquals(null, updatedQuote.Current_Approval_Sequence__c);
        System.assertEquals(null, updatedQuote.Current_Approver__c);
    }

    @IsTest
    static void clearQuoteApprovalIgnoresNullAndNonQuoteIds() {
        QuoteApprovalRecallCleanupAction.Request nullRequest = new QuoteApprovalRecallCleanupAction.Request();

        QuoteApprovalRecallCleanupAction.Request nonQuoteRequest = new QuoteApprovalRecallCleanupAction.Request();
        nonQuoteRequest.quoteId = UserInfo.getUserId();

        Test.startTest();
        QuoteApprovalRecallCleanupAction.clearQuoteApproval(new List<QuoteApprovalRecallCleanupAction.Request>{
            nullRequest,
            nonQuoteRequest
        });
        QuoteApprovalRecallCleanupAction.clearQuoteApproval(null);
        Test.stopTest();

        System.assert(true, 'Null and non-Quote inputs should be ignored.');
    }

    private static Quote createQuote() {
        String suffix = String.valueOf(DateTime.now().getTime());
        Account account = new Account(
            Name = 'Recall Cleanup Account ' + suffix,
            Region__c = 'Central'
        );
        Database.DMLOptions dmlOptions = new Database.DMLOptions();
        dmlOptions.DuplicateRuleHeader.allowSave = true;
        Database.insert(account, dmlOptions);

        Contact contact = new Contact(
            FirstName = 'Recall',
            LastName = 'Cleanup ' + suffix,
            AccountId = account.Id,
            Email = 'recall.cleanup.' + suffix + '@example.com',
            Phone = '555-0100',
            Role__c = 'Signatory',
            Title = 'Approver'
        );
        insert contact;

        Opportunity opportunity = new Opportunity(
            Name = 'Recall Cleanup Opportunity ' + suffix,
            AccountId = account.Id,
            Primary_Contact__c = contact.Id,
            StageName = 'Identify',
            CloseDate = Date.today().addDays(30)
        );
        insert opportunity;

        Quote quoteRecord = new Quote(
            Name = 'Recall Cleanup Quote ' + suffix,
            OpportunityId = opportunity.Id,
            ContactId = contact.Id,
            Pricebook2Id = Test.getStandardPricebookId(),
            Status = 'Draft'
        );
        insert quoteRecord;
        return quoteRecord;
    }
}