@IsTest
private class QuoteApprovalDraftResetHandlerTest {
    @IsTest
    static void statusToInReviewPopulatesApprovalReasonsBeforeApprovalAction() {
        Quote quoteRecord = createQuote('Draft', null);
        quoteRecord.Custom_SLA__c = true;
        update quoteRecord;

        quoteRecord.Status = 'In Review';
        update quoteRecord;

        Quote updatedQuote = [
            SELECT Status, Approval_Reasons__c
            FROM Quote
            WHERE Id = :quoteRecord.Id
        ];

        System.assertEquals('In Review', updatedQuote.Status);
        System.assertNotEquals(null, updatedQuote.Approval_Reasons__c);
        System.assert(
            updatedQuote.Approval_Reasons__c.contains('Custom SLA'),
            'Approval reasons should be visible when status first moves to In Review.'
        );
    }

    @IsTest
    static void statusToNeedsReviewPopulatesApprovalReasonsBeforeApprovalAction() {
        Quote quoteRecord = createQuote('Draft', null);
        quoteRecord.Custom_SLA__c = true;
        quoteRecord.Capacity_Reservation_KW__c = 200;
        update quoteRecord;

        quoteRecord.Status = 'Needs Review';
        update quoteRecord;

        Quote updatedQuote = [
            SELECT Status, Approval_Reasons__c
            FROM Quote
            WHERE Id = :quoteRecord.Id
        ];

        System.assertEquals('Needs Review', updatedQuote.Status);
        System.assertNotEquals(null, updatedQuote.Approval_Reasons__c);
        System.assert(
            updatedQuote.Approval_Reasons__c.contains('Custom SLA'),
            'Approval reasons should be visible when status first moves to Needs Review.'
        );
    }

    @IsTest
    static void statusBackToDraftClearsStaleApprovalFields() {
        Quote quoteRecord = createQuote('In Review', 'Pending Approval');
        update new Quote(
            Id = quoteRecord.Id,
            Approval_Reasons__c = '10. Solution Architect - Custom SLA',
            Approval_Assigned_To__c = UserInfo.getUserId(),
            Current_Approver__c = UserInfo.getUserId(),
            Current_Approval_Sequence__c = 10
        );

        update new Quote(
            Id = quoteRecord.Id,
            Status = 'Draft',
            Approval_Status__c = null
        );

        Quote updatedQuote = [
            SELECT Status, Approval_Status__c, Approval_Reasons__c, Approval_Assigned_To__c,
                Current_Approver__c, Current_Approval_Sequence__c
            FROM Quote
            WHERE Id = :quoteRecord.Id
        ];

        System.assertEquals('Draft', updatedQuote.Status);
        System.assertEquals(null, updatedQuote.Approval_Status__c);
        System.assertEquals(null, updatedQuote.Approval_Reasons__c);
        System.assertEquals(null, updatedQuote.Approval_Assigned_To__c);
        System.assertEquals(null, updatedQuote.Current_Approver__c);
        System.assertEquals(null, updatedQuote.Current_Approval_Sequence__c);
    }

    @IsTest
    static void rejectionStatusIsPreservedWhenQuoteReturnsToDraft() {
        Quote quoteRecord = createQuote('In Review', 'Pending Approval');

        update new Quote(
            Id = quoteRecord.Id,
            Status = 'Draft',
            Approval_Status__c = 'Rejected',
            Approval_Reasons__c = 'Rejected approval reason',
            Approval_Assigned_To__c = UserInfo.getUserId(),
            Current_Approver__c = UserInfo.getUserId(),
            Current_Approval_Sequence__c = 10
        );

        Quote updatedQuote = [
            SELECT Status, Approval_Status__c, Approval_Reasons__c, Approval_Assigned_To__c,
                Current_Approver__c, Current_Approval_Sequence__c
            FROM Quote
            WHERE Id = :quoteRecord.Id
        ];

        System.assertEquals('Draft', updatedQuote.Status);
        System.assertEquals('Rejected', updatedQuote.Approval_Status__c);
        System.assertEquals(null, updatedQuote.Approval_Reasons__c);
        System.assertEquals(null, updatedQuote.Approval_Assigned_To__c);
        System.assertEquals(null, updatedQuote.Current_Approver__c);
        System.assertEquals(null, updatedQuote.Current_Approval_Sequence__c);
    }

    @IsTest
    static void pendingApprovalAllowsApprovalStatusUpdate() {
        Quote quoteRecord = createQuote('In Review', 'Pending Approval');

        Database.SaveResult result = Database.update(
            new Quote(
                Id = quoteRecord.Id,
                Status = 'Rejected',
                Approval_Status__c = 'Rejected',
                Approval_Assigned_To__c = null,
                Current_Approval_Sequence__c = null
            ),
            false
        );

        System.assertEquals(true, result.isSuccess(), getErrors(result));
    }

    @IsTest
    static void pendingApprovalBlocksQuoteValueUpdate() {
        Quote quoteRecord = createQuote('In Review', 'Pending Approval');

        Database.SaveResult result = Database.update(
            new Quote(
                Id = quoteRecord.Id,
                Name = 'Draft Reset Quote Changed'
            ),
            false
        );

        System.assertEquals(false, result.isSuccess(), 'Pending approval quote edits should be blocked.');
        System.assert(
            getErrors(result).contains('Quote is pending approval'),
            'The lock message should explain why the quote edit failed.'
        );
    }

    private static String getErrors(Database.SaveResult result) {
        List<String> messages = new List<String>();
        for (Database.Error error : result.getErrors()) {
            messages.add(error.getMessage());
        }
        return String.join(messages, '; ');
    }

    private static Quote createQuote(String status, String approvalStatus) {
        Account account = new Account(
            Name = 'Draft Reset Account',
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
            FirstName = 'Draft',
            LastName = 'Reset',
            Email = 'draft.reset@example.com',
            Phone = '9999999999',
            Title = 'Approver',
            Role__c = 'Signatory',
            AccountId = account.Id
        );
        insert contact;

        Opportunity opportunity = new Opportunity(
            Name = 'Draft Reset Opportunity',
            AccountId = account.Id,
            Primary_Contact__c = contact.Id,
            StageName = 'Identify',
            CloseDate = Date.today().addDays(30)
        );
        insert opportunity;

        Quote quoteRecord = new Quote(
            Name = 'Draft Reset Quote',
            OpportunityId = opportunity.Id,
            ContactId = contact.Id,
            Pricebook2Id = Test.getStandardPricebookId(),
            Status = status
        );
        insert quoteRecord;

        if (approvalStatus != null) {
            update new Quote(
                Id = quoteRecord.Id,
                Approval_Status__c = approvalStatus
            );
        }
        return quoteRecord;
    }
}