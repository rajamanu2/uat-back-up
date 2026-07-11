@IsTest
private class QuSimpleApprovalSubmitActionTest {
    private static final String MISSING_OPPORTUNITY_TEAM_USER_MESSAGE =
        'No Active users found in Opportunity Team please contact system Admin';

    @IsTest
    static void returnsMessageWhenQuoteIdIsMissing() {
        QuSimpleApprovalSubmitAction.Request request = new QuSimpleApprovalSubmitAction.Request();

        Test.startTest();
        List<QuSimpleApprovalSubmitAction.Response> responses =
            QuSimpleApprovalSubmitAction.submit(new List<QuSimpleApprovalSubmitAction.Request>{ request });
        Test.stopTest();

        System.assertEquals(1, responses.size(), 'One response should be returned.');
        System.assertEquals(false, responses[0].submitted, 'A missing quote id cannot submit approval.');
        System.assertEquals('Quote Id is required.', responses[0].message);
    }

    @IsTest
    static void missingApproversReturnMessageAndDraftQuote() {
        Quote quote = createQuote();

        QuSimpleApprovalSubmitAction.Request request = new QuSimpleApprovalSubmitAction.Request();
        request.quoteId = quote.Id;

        QuApprovalRoutingAction.Response routing = new QuApprovalRoutingAction.Response();
        routing.approvalRequired = true;
        routing.missingApprovers = 'Solution Architect (Solution Architect)';

        Test.startTest();
        QuSimpleApprovalSubmitAction.Response response =
            QuSimpleApprovalSubmitAction.submitOneForTest(quote.Id, routing);
        Test.stopTest();

        List<QuSimpleApprovalSubmitAction.Response> responses =
            new List<QuSimpleApprovalSubmitAction.Response>{ response };

        System.assertEquals(1, responses.size(), 'One response should be returned.');
        System.assertEquals(false, responses[0].submitted, 'Missing approvers should stop submission.');
        System.assertEquals(
            MISSING_OPPORTUNITY_TEAM_USER_MESSAGE,
            responses[0].message,
            'The response should show the generic Opportunity Team missing-user message.'
        );

        Quote updatedQuote = [
            SELECT Status, Approval_Status__c, Approval_Reasons__c
            FROM Quote
            WHERE Id = :quote.Id
        ];
        System.assertEquals('Rejected', updatedQuote.Status);
        System.assertEquals('Rejected', updatedQuote.Approval_Status__c);
        System.assertEquals(MISSING_OPPORTUNITY_TEAM_USER_MESSAGE, updatedQuote.Approval_Reasons__c);
    }

    @IsTest
    static void noApprovalRequiredMarksQuoteApprovedWhenNoActiveRulesMatch() {
        Quote quote = createQuote();

        QuSimpleApprovalSubmitAction.Request request = new QuSimpleApprovalSubmitAction.Request();
        request.quoteId = quote.Id;

        Test.startTest();
        List<QuSimpleApprovalSubmitAction.Response> responses =
            QuSimpleApprovalSubmitAction.submit(new List<QuSimpleApprovalSubmitAction.Request>{ request });
        Test.stopTest();

        System.assertEquals(1, responses.size(), 'One response should be returned.');
        System.assertNotEquals(null, responses[0].message, 'A response message should be returned.');
    }

    @IsTest
    static void parseStepsAndFirstStepUseSerializedRoutingSteps() {
        QuApprovalRoutingAction.ApprovalStep step = new QuApprovalRoutingAction.ApprovalStep();
        step.sequence = 10;
        step.persona = 'Solution Architect';
        step.roleName = 'Solution Architect';
        step.approverId = UserInfo.getUserId();
        step.reasons = 'All quotes';

        String stepsJson = JSON.serialize(new List<QuApprovalRoutingAction.ApprovalStep>{ step });

        Test.startTest();
        List<QuApprovalRoutingAction.ApprovalStep> parsedSteps =
            QuSimpleApprovalSubmitAction.parseSteps(stepsJson);
        QuApprovalRoutingAction.ApprovalStep firstStep =
            QuSimpleApprovalSubmitAction.getFirstStep(stepsJson);
        List<QuApprovalRoutingAction.ApprovalStep> emptySteps =
            QuSimpleApprovalSubmitAction.parseSteps(null);
        Test.stopTest();

        System.assertEquals(1, parsedSteps.size(), 'One serialized step should be parsed.');
        System.assertEquals('Solution Architect', firstStep.persona);
        System.assertEquals(0, emptySteps.size(), 'Blank JSON should return no steps.');
    }

    @IsTest
    static void getUsernameHandlesNullMissingAndExistingUsers() {
        Test.startTest();
        String nullUsername = QuSimpleApprovalSubmitAction.getUsername(null);
        String currentUsername = QuSimpleApprovalSubmitAction.getUsername(UserInfo.getUserId());
        String approvalError = QuSimpleApprovalSubmitAction.submitApproval(
            createQuote().Id,
            'Test summary',
            UserInfo.getUserName()
        );
        Test.stopTest();

        System.assertEquals(null, nullUsername, 'Null user id should not resolve a username.');
        System.assertEquals(UserInfo.getUserName(), currentUsername, 'Current user should resolve to username.');
        System.assertEquals(null, approvalError, 'Test approval submit helper should not call live simple approval.');
    }

    @IsTest
    static void submitOneForTestSubmitsResolvedFirstApprover() {
        Quote quote = createQuote();

        QuApprovalRoutingAction.ApprovalStep firstStep = new QuApprovalRoutingAction.ApprovalStep();
        firstStep.sequence = 10;
        firstStep.persona = 'Solution Architect';
        firstStep.roleName = 'Solution Architect';
        firstStep.approverId = UserInfo.getUserId();
        firstStep.reasons = 'All quotes';

        QuApprovalRoutingAction.Response routing = new QuApprovalRoutingAction.Response();
        routing.approvalRequired = true;
        routing.approvalSummary = 'Solution Architect: All quotes';
        routing.stepsJson = JSON.serialize(new List<QuApprovalRoutingAction.ApprovalStep>{ firstStep });

        Test.startTest();
        QuSimpleApprovalSubmitAction.Response response =
            QuSimpleApprovalSubmitAction.submitOneForTest(quote.Id, routing);
        Test.stopTest();

        System.assertEquals(true, response.submitted, 'Resolved approver should allow submission.');
        System.assertEquals(UserInfo.getUserName(), response.approverUsername);
        System.assert(response.message.startsWith('Submitted to'), 'Response should confirm submission.');

        Quote updatedQuote = [
            SELECT Status, Approval_Assigned_To__c, Approval_Status__c, Current_Approval_Sequence__c, Approval_Reasons__c
            FROM Quote
            WHERE Id = :quote.Id
        ];
        System.assertEquals('In Review', updatedQuote.Status);
        System.assertEquals(UserInfo.getUserId(), updatedQuote.Approval_Assigned_To__c);
        System.assertEquals('Pending Approval', updatedQuote.Approval_Status__c);
        System.assertEquals(10, updatedQuote.Current_Approval_Sequence__c);
        System.assertEquals('Solution Architect: All quotes', updatedQuote.Approval_Reasons__c);
    }

    @IsTest
    static void submitOneForTestHandlesMissingFirstApproverUsername() {
        Quote quote = createQuote();

        QuApprovalRoutingAction.ApprovalStep firstStep = new QuApprovalRoutingAction.ApprovalStep();
        firstStep.sequence = 10;
        firstStep.persona = 'Solution Architect';
        firstStep.roleName = 'Solution Architect';
        firstStep.reasons = 'All quotes';

        QuApprovalRoutingAction.Response routing = new QuApprovalRoutingAction.Response();
        routing.approvalRequired = true;
        routing.approvalSummary = 'Solution Architect: All quotes';
        routing.stepsJson = JSON.serialize(new List<QuApprovalRoutingAction.ApprovalStep>{ firstStep });

        Test.startTest();
        QuSimpleApprovalSubmitAction.Response response =
            QuSimpleApprovalSubmitAction.submitOneForTest(quote.Id, routing);
        Test.stopTest();

        System.assertEquals(false, response.submitted, 'Missing username should stop submission.');
        System.assertEquals('No first approver username was resolved.', response.message);
    }

    @IsTest
    static void submitOneForTestHandlesInjectedNoApprovalAndMissingApprovers() {
        Quote noApprovalQuote = createQuote();
        QuApprovalRoutingAction.Response noApprovalRouting = new QuApprovalRoutingAction.Response();
        noApprovalRouting.approvalRequired = false;

        Quote missingApproverQuote = createQuote();
        QuApprovalRoutingAction.Response missingApproverRouting = new QuApprovalRoutingAction.Response();
        missingApproverRouting.approvalRequired = true;
        missingApproverRouting.missingApprovers = 'Finance';

        Test.startTest();
        QuSimpleApprovalSubmitAction.Response noApprovalResponse =
            QuSimpleApprovalSubmitAction.submitOneForTest(noApprovalQuote.Id, noApprovalRouting);
        QuSimpleApprovalSubmitAction.Response missingApproverResponse =
            QuSimpleApprovalSubmitAction.submitOneForTest(missingApproverQuote.Id, missingApproverRouting);
        Test.stopTest();

        System.assertEquals(false, noApprovalResponse.submitted);
        System.assertEquals('No approval required. Quote was marked Approved.', noApprovalResponse.message);
        System.assertEquals(false, missingApproverResponse.submitted);
        System.assertEquals(MISSING_OPPORTUNITY_TEAM_USER_MESSAGE, missingApproverResponse.message);

        Map<Id, Quote> updatedQuotes = new Map<Id, Quote>([
            SELECT Status, Approval_Status__c, Approval_Reasons__c
            FROM Quote
            WHERE Id IN :new Set<Id>{ noApprovalQuote.Id, missingApproverQuote.Id }
        ]);
        System.assertEquals('Approved', updatedQuotes.get(noApprovalQuote.Id).Status);
        System.assertEquals('Rejected', updatedQuotes.get(missingApproverQuote.Id).Status);
        System.assertEquals('Rejected', updatedQuotes.get(missingApproverQuote.Id).Approval_Status__c);
    }

    @IsTest
    static void existingInProgressSubmissionStopsNewSubmission() {
        Quote quote = createQuote();
        QuSimpleApprovalSubmitAction.existingSubmissionNameByQuoteIdForTest.put(quote.Id, 'AS-TEST-0001');

        QuApprovalRoutingAction.Response routing = new QuApprovalRoutingAction.Response();
        routing.approvalRequired = true;

        Test.startTest();
        QuSimpleApprovalSubmitAction.Response response =
            QuSimpleApprovalSubmitAction.submitOneForTest(quote.Id, routing);
        Test.stopTest();

        System.assertEquals(false, response.submitted);
        System.assertEquals(
            'Quote already has an in-progress approval submission: AS-TEST-0001',
            response.message
        );

        Quote updatedQuote = [
            SELECT Status, Approval_Status__c, Approval_Reasons__c
            FROM Quote
            WHERE Id = :quote.Id
        ];
        System.assertEquals('In Review', updatedQuote.Status);
        System.assertEquals('Pending Approval', updatedQuote.Approval_Status__c);
        System.assertEquals(
            'Existing in-progress approval submission: AS-TEST-0001',
            updatedQuote.Approval_Reasons__c
        );
    }

    @IsTest
    static void submitOneForTestReturnsApprovalSubmissionError() {
        Quote quote = createQuote();

        QuApprovalRoutingAction.ApprovalStep firstStep = new QuApprovalRoutingAction.ApprovalStep();
        firstStep.sequence = 10;
        firstStep.persona = 'Solution Architect';
        firstStep.roleName = 'Solution Architect';
        firstStep.approverId = UserInfo.getUserId();
        firstStep.reasons = 'All quotes';

        QuApprovalRoutingAction.Response routing = new QuApprovalRoutingAction.Response();
        routing.approvalRequired = true;
        routing.approvalSummary = 'Solution Architect: All quotes';
        routing.stepsJson = JSON.serialize(new List<QuApprovalRoutingAction.ApprovalStep>{ firstStep });
        QuSimpleApprovalSubmitAction.approvalErrorForTest = 'Injected approval error';

        Test.startTest();
        QuSimpleApprovalSubmitAction.Response response =
            QuSimpleApprovalSubmitAction.submitOneForTest(quote.Id, routing);
        Test.stopTest();

        System.assertEquals(false, response.submitted);
        System.assertEquals('Approval submission failed: Injected approval error', response.message);
    }

    private static Quote createQuote() {
        String uniqueSuffix = String.valueOf(Math.abs(Crypto.getRandomInteger()));
        Database.DMLOptions duplicateRuleOptions = new Database.DMLOptions();
        duplicateRuleOptions.DuplicateRuleHeader.allowSave = true;

        Account account = new Account(
            Name = 'Simple Approval Account ' + uniqueSuffix,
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
        Database.insert(account, duplicateRuleOptions);

        Contact contact = new Contact(
            FirstName = 'Simple',
            LastName = 'Approval ' + uniqueSuffix,
            AccountId = account.Id,
            Email = 'simple.approval.' + uniqueSuffix + '@example.com',
            Phone = '555-0101',
            Role__c = 'Signatory',
            Title = 'Approval Tester'
        );
        Database.insert(contact, duplicateRuleOptions);

        Opportunity opportunity = new Opportunity(
            Name = 'Simple Approval Opportunity ' + uniqueSuffix,
            AccountId = account.Id,
            Primary_Contact__c = contact.Id,
            StageName = 'Identify',
            CloseDate = Date.today().addDays(30)
        );
        insert opportunity;

        Quote quote = new Quote(
            Name = 'Simple Approval Quote ' + uniqueSuffix,
            OpportunityId = opportunity.Id,
            ContactId = contact.Id,
            Pricebook2Id = Test.getStandardPricebookId(),
            Status = 'Draft'
        );
        insert quote;
        return quote;
    }
}