@IsTest
private class QuApprovalRoutingActionTest {
    @IsTest
    static void nullQuoteIdReturnsValidationMessage() {
        QuApprovalRoutingAction.Request request = new QuApprovalRoutingAction.Request();

        Test.startTest();
        List<QuApprovalRoutingAction.Response> responses = QuApprovalRoutingAction.evaluate(
            new List<QuApprovalRoutingAction.Request>{ request }
        );
        Test.stopTest();

        System.assertEquals(1, responses.size(), 'One response should be returned per request.');
        System.assertEquals(false, responses[0].approvalRequired, 'Missing quote Id should not evaluate approval.');
        System.assertEquals('Quote Id is required.', responses[0].missingApprovers);
        System.assertEquals('[]', responses[0].stepsJson);
    }

    @IsTest
    static void quoteInputsReturnOrderedApprovalPlan() {
        Account account = new Account(Name = 'Approval Routing Account');
        insert account;

        Contact contact = new Contact(
            FirstName = 'Approval',
            LastName = 'Contact',
            AccountId = account.Id
        );
        insert contact;

        Opportunity opportunity = new Opportunity(
            Name = 'Approval Routing Opportunity',
            AccountId = account.Id,
            Primary_Contact__c = contact.Id,
            StageName = 'Prospecting',
            CloseDate = Date.today().addDays(30)
        );
        insert opportunity;

        Quote quote = new Quote(
            Name = 'Approval Routing Quote',
            OpportunityId = opportunity.Id,
            ContactId = contact.Id,
            Pricebook2Id = Test.getStandardPricebookId(),
            Status = 'Draft',
            Custom_SLA__c = true,
            Non_Standard_Commercial_Terms__c = true,
            Non_Standard_Legal_Terms__c = true,
            Capacity_Reservation_KW__c = 250
        );
        insert quote;

        QuApprovalRoutingAction.Request request = new QuApprovalRoutingAction.Request();
        request.quoteId = quote.Id;

        Test.startTest();
        List<QuApprovalRoutingAction.Response> responses = QuApprovalRoutingAction.evaluate(
            new List<QuApprovalRoutingAction.Request>{ request }
        );
        Test.stopTest();

        System.assertEquals(1, responses.size(), 'One response should be returned per request.');
        System.assertEquals(true, responses[0].approvalRequired, 'Triggered rules should require approval.');
        System.assert(responses[0].approvalSummary.contains('Solution Architect'), 'Solution Architect should be included.');
        System.assert(responses[0].approvalSummary.contains('Finance'), 'Commercial terms should include Finance.');
        System.assert(responses[0].approvalSummary.contains('Legal'), 'Legal terms should include Legal.');
        System.assert(!responses[0].approvalSummary.contains('; '), 'Summary reasons should render as separate lines.');
        System.assert(responses[0].approvalSummary.contains('Finance - Custom SLA'), 'Finance SLA reason should be on its own line.');
        System.assert(
            responses[0].approvalSummary.contains('Finance - Non-standard commercial terms'),
            'Finance commercial terms reason should be on its own line.'
        );
        System.assert(responses[0].stepsJson.contains('Custom SLA'), 'Step JSON should include quote-level rule reasons.');
    }
}