@IsTest
private class QuApprovalAssigneeActionTest {
    @IsTest
    static void setAssigneeStoresActiveUserOnQuote() {
        Quote quote = createQuote();

        QuApprovalAssigneeAction.Request request = new QuApprovalAssigneeAction.Request();
        request.quoteId = quote.Id;
        request.approverUsername = UserInfo.getUserName();

        Test.startTest();
        QuApprovalAssigneeAction.setAssignee(new List<QuApprovalAssigneeAction.Request>{ request });
        Test.stopTest();

        Quote updatedQuote = [
            SELECT Approval_Assigned_To__c
            FROM Quote
            WHERE Id = :quote.Id
        ];
        System.assertEquals(
            UserInfo.getUserId(),
            updatedQuote.Approval_Assigned_To__c,
            'The quote should store the resolved active approver user.'
        );
    }

    @IsTest
    static void unknownUsernameClearsApprovalAssignee() {
        Quote quote = createQuote();
        quote.Approval_Assigned_To__c = UserInfo.getUserId();
        update quote;

        QuApprovalAssigneeAction.Request request = new QuApprovalAssigneeAction.Request();
        request.quoteId = quote.Id;
        request.approverUsername = 'missing.approver.' + System.currentTimeMillis() + '@example.invalid';

        Test.startTest();
        QuApprovalAssigneeAction.setAssignee(new List<QuApprovalAssigneeAction.Request>{ request });
        Test.stopTest();

        Quote updatedQuote = [
            SELECT Approval_Assigned_To__c
            FROM Quote
            WHERE Id = :quote.Id
        ];
        System.assertEquals(
            null,
            updatedQuote.Approval_Assigned_To__c,
            'If the approver username cannot be resolved, the current approval assignee should be cleared.'
        );
    }

    @IsTest
    static void nullAndEmptyRequestsDoNotFail() {
        Quote quote = createQuote();

        QuApprovalAssigneeAction.Request missingQuote = new QuApprovalAssigneeAction.Request();
        missingQuote.approverUsername = UserInfo.getUserName();

        QuApprovalAssigneeAction.Request blankUsername = new QuApprovalAssigneeAction.Request();
        blankUsername.quoteId = quote.Id;
        blankUsername.approverUsername = ' ';

        Test.startTest();
        QuApprovalAssigneeAction.setAssignee(null);
        QuApprovalAssigneeAction.setAssignee(new List<QuApprovalAssigneeAction.Request>());
        QuApprovalAssigneeAction.setAssignee(new List<QuApprovalAssigneeAction.Request>{
            null,
            missingQuote,
            blankUsername
        });
        Test.stopTest();

        Quote updatedQuote = [
            SELECT Approval_Assigned_To__c
            FROM Quote
            WHERE Id = :quote.Id
        ];
        System.assertEquals(
            null,
            updatedQuote.Approval_Assigned_To__c,
            'Null, empty, and incomplete requests should not assign an approver.'
        );
    }

    private static Quote createQuote() {
        Account account = new Account(Name = 'Approval Assignee Account');
        insert account;

        Contact contact = new Contact(
            FirstName = 'Approval',
            LastName = 'Assignee',
            AccountId = account.Id
        );
        insert contact;

        Opportunity opportunity = new Opportunity(
            Name = 'Approval Assignee Opportunity',
            AccountId = account.Id,
            Primary_Contact__c = contact.Id,
            StageName = 'Prospecting',
            CloseDate = Date.today().addDays(30)
        );
        insert opportunity;

        Quote quote = new Quote(
            Name = 'Approval Assignee Quote',
            OpportunityId = opportunity.Id,
            ContactId = contact.Id,
            Pricebook2Id = Test.getStandardPricebookId(),
            Status = 'Draft'
        );
        insert quote;
        return quote;
    }
}