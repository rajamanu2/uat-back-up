@IsTest
private class QuoteApprovalHistoryControllerTest {
    @IsTest
    static void nullQuoteReturnsNoRows() {
        Test.startTest();
        List<QuoteApprovalHistoryController.ApprovalHistoryRow> rows =
            QuoteApprovalHistoryController.getApprovalHistory(null);
        Test.stopTest();

        System.assertEquals(0, rows.size(), 'Null quote id should not return rows.');
    }

    @IsTest
    static void unsupportedRecordIdReturnsNoRows() {
        Account account = createAccount('Approval History Account');
        insert account;

        Test.startTest();
        List<QuoteApprovalHistoryController.ApprovalHistoryRow> rows =
            QuoteApprovalHistoryController.getApprovalHistory(account.Id);
        Test.stopTest();

        System.assertEquals(0, rows.size(), 'Unsupported record ids should not return approval history.');
    }

    @IsTest
    static void approvalRecordIdsWithoutRelatedQuoteReturnNoRows() {
        Id fakeWorkItemId = Id.valueOf('9jR000000000001');
        Id fakeSubmissionId = Id.valueOf('9iP000000000001');

        Test.startTest();
        List<QuoteApprovalHistoryController.ApprovalHistoryRow> workItemRows =
            QuoteApprovalHistoryController.getApprovalHistory(fakeWorkItemId);
        List<QuoteApprovalHistoryController.ApprovalHistoryRow> submissionRows =
            QuoteApprovalHistoryController.getApprovalHistory(fakeSubmissionId);
        Test.stopTest();

        System.assertEquals(0, workItemRows.size(), 'Missing approval work item should not return rows.');
        System.assertEquals(0, submissionRows.size(), 'Missing approval submission should not return rows.');
    }

    @IsTest
    static void quoteWithoutApprovalsReturnsNoRows() {
        Quote quote = createQuote();

        Test.startTest();
        List<QuoteApprovalHistoryController.ApprovalHistoryRow> rows =
            QuoteApprovalHistoryController.getApprovalHistory(quote.Id);
        Test.stopTest();

        System.assertEquals(0, rows.size(), 'A quote with no approval records should not return rows.');
    }

    @IsTest
    static void reviewRequiresWorkItemId() {
        Test.startTest();
        try {
            QuoteApprovalHistoryController.reviewApprovalWorkItem(
                null,
                'Approved',
                new List<String>{ 'Approved' },
                null
            );
            System.assert(false, 'Expected null work item id to throw.');
        } catch (AuraHandledException expected) {
            System.assert(true, 'Expected validation exception.');
        }
        Test.stopTest();
    }

    @IsTest
    static void reviewRequiresValidDecision() {
        Test.startTest();
        try {
            QuoteApprovalHistoryController.reviewApprovalWorkItem(
                UserInfo.getUserId(),
                'Maybe',
                new List<String>{ 'Approved' },
                null
            );
            System.assert(false, 'Expected invalid decision to throw.');
        } catch (AuraHandledException expected) {
            System.assert(true, 'Expected validation exception.');
        }
        Test.stopTest();
    }

    @IsTest
    static void helperMethodsReturnExpectedRoutingValues() {
        QuApprovalRoutingAction.ApprovalStep firstStep = new QuApprovalRoutingAction.ApprovalStep();
        firstStep.sequence = 10;
        firstStep.persona = 'Solution Architect';
        firstStep.approverId = UserInfo.getUserId();

        QuApprovalRoutingAction.ApprovalStep secondStep = new QuApprovalRoutingAction.ApprovalStep();
        secondStep.sequence = 20;
        secondStep.persona = 'VP DC Ops';

        List<QuApprovalRoutingAction.ApprovalStep> steps = new List<QuApprovalRoutingAction.ApprovalStep>{
            firstStep,
            secondStep
        };
        String stepsJson = JSON.serialize(steps);

        Test.startTest();
        List<QuApprovalRoutingAction.ApprovalStep> parsedSteps =
            QuoteApprovalHistoryController.parseSteps(stepsJson);
        Integer inferredSequence = QuoteApprovalHistoryController.inferCurrentSequence(parsedSteps, UserInfo.getUserId());
        QuApprovalRoutingAction.ApprovalStep nextStep =
            QuoteApprovalHistoryController.getNextStep(parsedSteps, 10);
        QuApprovalRoutingAction.ApprovalStep firstWhenSequenceUnknown =
            QuoteApprovalHistoryController.getNextStep(parsedSteps, null);
        List<QuApprovalRoutingAction.ApprovalStep> blankParsedSteps =
            QuoteApprovalHistoryController.parseSteps('');
        Integer emptyInferredSequence = QuoteApprovalHistoryController.inferCurrentSequence(
            new List<QuApprovalRoutingAction.ApprovalStep>(),
            UserInfo.getUserId()
        );
        Integer fallbackInferredSequence = QuoteApprovalHistoryController.inferCurrentSequence(
            parsedSteps,
            Test.getStandardPricebookId()
        );
        QuApprovalRoutingAction.ApprovalStep emptyNextStep =
            QuoteApprovalHistoryController.getNextStep(new List<QuApprovalRoutingAction.ApprovalStep>(), null);
        String currentUsername = QuoteApprovalHistoryController.getUsername(UserInfo.getUserId());
        String nullUsername = QuoteApprovalHistoryController.getUsername(null);
        Boolean isSystemAdmin = QuoteApprovalHistoryController.isCurrentUserSystemAdmin();
        Test.stopTest();

        System.assertEquals(2, parsedSteps.size(), 'Serialized routing steps should parse.');
        System.assertEquals(10, inferredSequence, 'Sequence should be inferred from approved user.');
        System.assertEquals('VP DC Ops', nextStep.persona, 'Next step should be the next higher sequence.');
        System.assertEquals('Solution Architect', firstWhenSequenceUnknown.persona, 'Unknown sequence starts at first step.');
        System.assertEquals(0, blankParsedSteps.size(), 'Blank JSON should return no steps.');
        System.assertEquals(null, emptyInferredSequence, 'Empty steps should not infer a sequence.');
        System.assertEquals(10, fallbackInferredSequence, 'Unknown approved user falls back to first sequence.');
        System.assertEquals(null, emptyNextStep, 'Empty steps should not return a next step.');
        System.assertEquals(UserInfo.getUserName(), currentUsername, 'Current user should resolve to username.');
        System.assertEquals(null, nullUsername, 'Null user should not resolve a username.');
        System.assertNotEquals(null, isSystemAdmin, 'System admin check should return a Boolean.');
    }

    @IsTest
    static void buildReviewCommentsRequiresAndFormatsAdditionalInfo() {
        Test.startTest();
        String approvedComments = QuoteApprovalHistoryController.buildReviewComments(
            'Approved',
            new List<String>{ 'Approved - Retention', 'Approved - Strategic Account/Vertical' },
            'Optional note'
        );
        String rejectedComments = QuoteApprovalHistoryController.buildReviewComments(
            'Rejected',
            new List<String>{ 'Rejected - Technical issues' },
            null
        );
        try {
            QuoteApprovalHistoryController.buildReviewComments('Approved', new List<String>(), 'Missing info');
            System.assert(false, 'Expected missing Additional Info to throw.');
        } catch (AuraHandledException expected) {
            System.assert(true, 'Expected Additional Info required exception.');
        }
        try {
            QuoteApprovalHistoryController.buildReviewComments(
                'Rejected',
                new List<String>{ 'Approved' },
                'Wrong decision option'
            );
            System.assert(false, 'Expected invalid Additional Info to throw.');
        } catch (AuraHandledException expected) {
            System.assert(true, 'Expected invalid Additional Info exception.');
        }
        Test.stopTest();

        System.assert(
            approvedComments.contains('Additional Info: Approved - Retention; Approved - Strategic Account/Vertical'),
            'Selected Additional Info values should be captured for reporting.'
        );
        System.assert(
            approvedComments.contains('Comments: Optional note'),
            'Optional reviewer comments should remain separate.'
        );
        System.assertEquals(
            'Additional Info: Rejected - Technical issues',
            rejectedComments,
            'Comments should be omitted when not provided.'
        );
    }

    @IsTest
    static void evaluateRoutingForTestReturnsAResponseForQuote() {
        Quote quote = createQuote();

        Test.startTest();
        QuApprovalRoutingAction.Response response = QuoteApprovalHistoryController.evaluateRouting(quote.Id);
        Test.stopTest();

        System.assertNotEquals(null, response, 'Routing evaluation should return a response object.');
    }

    @IsTest
    static void stageNamePrefersOpportunityTeamRoleThenUserRoleThenCondition() {
        ApprovalWorkItem workItem = new ApprovalWorkItem();
        workItem.AssignedToId = UserInfo.getUserId();
        workItem.ApprovalConditionName = 'Send Item For Approval';

        Map<Id, String> opportunityRoles = new Map<Id, String>{
            UserInfo.getUserId() => 'Finance'
        };
        Map<Id, String> userRoles = new Map<Id, String>{
            UserInfo.getUserId() => 'CFO'
        };

        Test.startTest();
        String opportunityRoleStage = QuoteApprovalHistoryController.resolveApprovalStageName(
            workItem,
            opportunityRoles,
            userRoles
        );
        String userRoleStage = QuoteApprovalHistoryController.resolveApprovalStageName(
            workItem,
            new Map<Id, String>(),
            userRoles
        );
        String fallbackStage = QuoteApprovalHistoryController.resolveApprovalStageName(
            workItem,
            new Map<Id, String>(),
            new Map<Id, String>()
        );
        Test.stopTest();

        System.assertEquals('Finance', opportunityRoleStage);
        System.assertEquals('CFO', userRoleStage);
        System.assertEquals('Send Item For Approval', fallbackStage);
    }

    @IsTest
    static void rowBuildersMapWorkItemAndSubmissionFieldsForLwc() {
        Quote quote = createQuote();

        ApprovalSubmission submission = (ApprovalSubmission) JSON.deserialize(
            '{"Name":"AS-000000001","Status":"InProgress","Comments":"Submitted for quote approval.","CreatedDate":"2026-05-14T10:00:00.000Z"}',
            ApprovalSubmission.class
        );
        ApprovalWorkItem workItem = (ApprovalWorkItem) JSON.deserialize(
            '{"Name":"AWI-000000001","Status":"Assigned","Comments":"","ApprovalConditionName":"Send Item For Approval","CreatedDate":"2026-05-14T10:01:00.000Z","AssignedToId":"' + UserInfo.getUserId() + '"}',
            ApprovalWorkItem.class
        );
        workItem.AssignedToId = UserInfo.getUserId();

        Map<Id, String> opportunityRoles = new Map<Id, String>{
            UserInfo.getUserId() => 'Solution Architect'
        };

        Test.startTest();
        QuoteApprovalHistoryController.ApprovalHistoryRow workItemRow =
            QuoteApprovalHistoryController.buildWorkItemRow(
                quote,
                workItem,
                submission,
                workItem,
                opportunityRoles,
                new Map<Id, String>(),
                false
            );
        QuoteApprovalHistoryController.ApprovalHistoryRow adminReviewRow =
            QuoteApprovalHistoryController.buildWorkItemRow(
                quote,
                workItem,
                submission,
                workItem,
                new Map<Id, String>(),
                new Map<Id, String>{ UserInfo.getUserId() => 'CFO' },
                true
            );
        QuoteApprovalHistoryController.ApprovalHistoryRow submissionOnlyRow =
            QuoteApprovalHistoryController.buildSubmissionOnlyRow(quote, submission);
        Test.stopTest();

        System.assertEquals(quote.Id, workItemRow.relatedRecordId);
        System.assertEquals('Quote', workItemRow.relatedRecordObject);
        System.assertEquals('Solution Architect', workItemRow.approvalStageName);
        System.assertEquals('Assigned', workItemRow.workItemStatus);
        System.assertEquals('Submitted for quote approval.', workItemRow.displayComments);
        System.assertEquals(UserInfo.getUserId(), workItemRow.assignedToId);
        System.assertEquals(true, workItemRow.canReview);

        System.assertEquals('CFO', adminReviewRow.approvalStageName);
        System.assertEquals(true, adminReviewRow.canReview);
        System.assertEquals('AS-000000001', submissionOnlyRow.approvalSubmissionName);
        System.assertEquals('InProgress', submissionOnlyRow.submissionStatus);
        System.assertEquals('Submitted for quote approval.', submissionOnlyRow.displayComments);
    }

    @IsTest
    static void buildHistoryRowsForTestCombinesWorkItemsAndSubmissionOnlyRows() {
        Quote quote = createQuote();

        ApprovalSubmission submittedOnly = (ApprovalSubmission) JSON.deserialize(
            '{"Name":"AS-000000002","Status":"Approved","Comments":"Previous approval comment.","CreatedDate":"2026-05-14T09:00:00.000Z"}',
            ApprovalSubmission.class
        );
        submittedOnly.Id = Id.valueOf('9iP000000000001');
        ApprovalWorkItem pendingWorkItem = (ApprovalWorkItem) JSON.deserialize(
            '{"Name":"AWI-000000002","Status":"Assigned","Comments":"Pending finance comment.","ApprovalConditionName":"Send Item For Approval","CreatedDate":"2026-05-14T10:01:00.000Z","AssignedToId":"' + UserInfo.getUserId() + '"}',
            ApprovalWorkItem.class
        );
        pendingWorkItem.AssignedToId = UserInfo.getUserId();

        ApprovalSubmission representedSubmission = (ApprovalSubmission) JSON.deserialize(
            '{"Name":"AS-000000003","Status":"InProgress","Comments":"Represented by work item.","CreatedDate":"2026-05-14T10:02:00.000Z"}',
            ApprovalSubmission.class
        );
        representedSubmission.Id = Id.valueOf('9iP000000000002');

        ApprovalWorkItem approvedWorkItem = (ApprovalWorkItem) JSON.deserialize(
            '{"Name":"AWI-000000003","Status":"Approved","Comments":"Approved by solution architect.","ApprovalConditionName":"Solution Architect","CreatedDate":"2026-05-14T10:00:00.000Z","AssignedToId":"' + UserInfo.getUserId() + '"}',
            ApprovalWorkItem.class
        );
        approvedWorkItem.AssignedToId = UserInfo.getUserId();
        approvedWorkItem.ApprovalSubmissionId = representedSubmission.Id;

        Test.startTest();
        List<QuoteApprovalHistoryController.ApprovalHistoryRow> rows =
            QuoteApprovalHistoryController.buildHistoryRowsForTest(
                quote,
                new List<ApprovalWorkItem>{ pendingWorkItem, approvedWorkItem },
                new List<ApprovalSubmission>{ submittedOnly, representedSubmission },
                new Map<Id, String>{ UserInfo.getUserId() => 'Finance' },
                new Map<Id, String>(),
                true
            );
        Test.stopTest();

        QuoteApprovalHistoryController.ApprovalHistoryRow pendingRow;
        QuoteApprovalHistoryController.ApprovalHistoryRow approvedRow;
        QuoteApprovalHistoryController.ApprovalHistoryRow submissionOnlyRow;
        for (QuoteApprovalHistoryController.ApprovalHistoryRow row : rows) {
            if (row.approvalWorkItemName == 'AWI-000000002') {
                pendingRow = row;
            } else if (row.approvalWorkItemName == 'AWI-000000003') {
                approvedRow = row;
            } else if (row.approvalSubmissionName == 'AS-000000002') {
                submissionOnlyRow = row;
            }
        }

        System.assertEquals(3, rows.size(), 'Injected rows should include work items and submission-only records.');
        System.assertNotEquals(null, pendingRow, 'Pending work item row should be present.');
        System.assertEquals('Finance', pendingRow.approvalStageName, 'Opportunity team role should be used as stage.');
        System.assertEquals('Pending finance comment.', pendingRow.displayComments);
        System.assertEquals(true, pendingRow.canReview, 'Admins can review assigned pending work items.');
        System.assertNotEquals(null, approvedRow, 'Approved work item row should be present.');
        System.assertEquals('Approved by solution architect.', approvedRow.displayComments);
        System.assertEquals('AS-000000003', approvedRow.approvalSubmissionName);
        System.assertEquals(false, approvedRow.canReview, 'Already approved work items should not be reviewable.');
        System.assertNotEquals(null, submissionOnlyRow, 'Submission-only row should be present.');
        System.assertEquals('Previous approval comment.', submissionOnlyRow.displayComments);
    }

    @IsTest
    static void buildQueriedHistoryRowsForTestResolvesRolesAndIds() {
        Quote quote = createQuote();
        Boolean teamMemberCreated = createOpportunityTeamMember(
            quote.OpportunityId,
            UserInfo.getUserId(),
            'Finance'
        );

        ApprovalSubmission submission = (ApprovalSubmission) JSON.deserialize(
            '{"Name":"AS-QUERY-PATH","Status":"InProgress","Comments":"Query path submission","CreatedDate":"2026-05-14T10:02:00.000Z"}',
            ApprovalSubmission.class
        );
        submission.Id = Id.valueOf('9iP000000000006');
        ApprovalWorkItem workItem = (ApprovalWorkItem) JSON.deserialize(
            '{"Name":"AWI-QUERY-PATH","Status":"Assigned","Comments":"","ApprovalConditionName":"Send Item For Approval","CreatedDate":"2026-05-14T10:03:00.000Z","AssignedToId":"' + UserInfo.getUserId() + '"}',
            ApprovalWorkItem.class
        );
        workItem.AssignedToId = UserInfo.getUserId();
        workItem.ApprovalSubmissionId = submission.Id;

        Test.startTest();
        Set<Id> submissionIds = QuoteApprovalHistoryController.collectSubmissionIds(new List<ApprovalWorkItem>{ workItem });
        Set<Id> assignedToIds = QuoteApprovalHistoryController.collectAssignedToIds(new List<ApprovalWorkItem>{ workItem });
        List<QuoteApprovalHistoryController.ApprovalHistoryRow> rows =
            QuoteApprovalHistoryController.buildQueriedHistoryRowsForTest(
                quote,
                new List<ApprovalWorkItem>{ workItem },
                new List<ApprovalSubmission>{ submission },
                true
            );
        Test.stopTest();

        System.assertEquals(new Set<Id>{ submission.Id }, submissionIds);
        System.assertEquals(new Set<Id>{ UserInfo.getUserId() }, assignedToIds);
        System.assertEquals(1, rows.size());
        System.assertEquals(
            teamMemberCreated ? 'Finance' : 'Send Item For Approval',
            rows[0].approvalStageName
        );
        System.assertEquals('Query path submission', rows[0].displayComments);
        System.assertEquals(true, rows[0].canReview);
    }

    @IsTest
    static void advanceQuoteApprovalForTestMovesToNextStepAndFinalApproval() {
        Quote nextStepQuote = createQuote();
        update new Quote(Id = nextStepQuote.Id, Current_Approval_Sequence__c = 10);
        Quote inferredStepQuote = createQuote();

        QuApprovalRoutingAction.ApprovalStep firstStep = new QuApprovalRoutingAction.ApprovalStep();
        firstStep.sequence = 10;
        firstStep.persona = 'Solution Architect';
        firstStep.approverId = UserInfo.getUserId();
        firstStep.reasons = 'All quotes';

        QuApprovalRoutingAction.ApprovalStep nextStep = new QuApprovalRoutingAction.ApprovalStep();
        nextStep.sequence = 20;
        nextStep.persona = 'Finance';
        nextStep.approverId = UserInfo.getUserId();
        nextStep.reasons = 'Finance approval required';

        QuApprovalRoutingAction.Response routing = new QuApprovalRoutingAction.Response();
        routing.approvalSummary = 'Solution Architect; Finance';
        routing.stepsJson = JSON.serialize(new List<QuApprovalRoutingAction.ApprovalStep>{ firstStep, nextStep });

        Quote finalStepQuote = createQuote();
        update new Quote(Id = finalStepQuote.Id, Current_Approval_Sequence__c = 20);

        Test.startTest();
        QuoteApprovalHistoryController.advanceQuoteApprovalForTest(
            inferredStepQuote.Id,
            UserInfo.getUserId(),
            routing
        );
        QuoteApprovalHistoryController.advanceQuoteApprovalForTest(
            nextStepQuote.Id,
            UserInfo.getUserId(),
            routing
        );
        QuoteApprovalHistoryController.advanceQuoteApprovalForTest(
            finalStepQuote.Id,
            UserInfo.getUserId(),
            routing
        );
        String nextApprovalError = QuoteApprovalHistoryController.submitNextApproval(
            nextStepQuote.Id,
            'Finance',
            'Finance approval required',
            UserInfo.getUserName()
        );
        Test.stopTest();

        Map<Id, Quote> quotesById = new Map<Id, Quote>([
            SELECT Status, Approval_Status__c, Approval_Assigned_To__c, Current_Approval_Sequence__c, Approval_Reasons__c
            FROM Quote
            WHERE Id IN :new Set<Id>{ inferredStepQuote.Id, nextStepQuote.Id, finalStepQuote.Id }
        ]);

        Quote updatedInferredStepQuote = quotesById.get(inferredStepQuote.Id);
        System.assertEquals('In Review', updatedInferredStepQuote.Status);
        System.assertEquals(20, updatedInferredStepQuote.Current_Approval_Sequence__c);

        Quote updatedNextStepQuote = quotesById.get(nextStepQuote.Id);
        System.assertEquals('In Review', updatedNextStepQuote.Status);
        System.assertEquals('Pending Approval', updatedNextStepQuote.Approval_Status__c);
        System.assertEquals(UserInfo.getUserId(), updatedNextStepQuote.Approval_Assigned_To__c);
        System.assertEquals(20, updatedNextStepQuote.Current_Approval_Sequence__c);
        System.assert(
            updatedNextStepQuote.Approval_Reasons__c.contains(
                '10. Solution Architect - Solution Architect approval required for all quotes'
            ),
            'Approval reasons should include the active approval summary.'
        );

        Quote updatedFinalStepQuote = quotesById.get(finalStepQuote.Id);
        System.assertEquals('Approved', updatedFinalStepQuote.Status);
        System.assertEquals('Approved', updatedFinalStepQuote.Approval_Status__c);
        System.assertEquals(null, updatedFinalStepQuote.Approval_Assigned_To__c);
        System.assertEquals(null, updatedFinalStepQuote.Current_Approval_Sequence__c);
        System.assertEquals(null, nextApprovalError);
    }

    @IsTest
    static void advanceQuoteApprovalForTestRequiresNextApproverUsername() {
        Quote quote = createQuote();
        update new Quote(Id = quote.Id, Current_Approval_Sequence__c = 10);

        QuApprovalRoutingAction.ApprovalStep firstStep = new QuApprovalRoutingAction.ApprovalStep();
        firstStep.sequence = 10;
        firstStep.persona = 'Solution Architect';
        firstStep.approverId = UserInfo.getUserId();

        QuApprovalRoutingAction.ApprovalStep nextStep = new QuApprovalRoutingAction.ApprovalStep();
        nextStep.sequence = 20;
        nextStep.persona = 'Finance';

        QuApprovalRoutingAction.Response routing = new QuApprovalRoutingAction.Response();
        routing.stepsJson = JSON.serialize(new List<QuApprovalRoutingAction.ApprovalStep>{ firstStep, nextStep });

        Test.startTest();
        try {
            QuoteApprovalHistoryController.advanceQuoteApprovalForTest(quote.Id, UserInfo.getUserId(), routing);
            System.assert(false, 'Expected missing next approver username to throw.');
        } catch (AuraHandledException expected) {
            System.assert(true, 'Expected missing username exception.');
        }
        Test.stopTest();
    }

    @IsTest
    static void applyReviewDecisionForTestRejectsQuoteAndIgnoresNonQuoteRecord() {
        Quote quote = createQuote();
        Quote approvedQuote = createQuote();
        update new Quote(
            Id = quote.Id,
            Status = 'In Review',
            Approval_Status__c = 'Pending Approval',
            Approval_Assigned_To__c = UserInfo.getUserId(),
            Current_Approval_Sequence__c = 10
        );
        update new Quote(
            Id = approvedQuote.Id,
            Status = 'In Review',
            Approval_Status__c = 'Pending Approval',
            Approval_Assigned_To__c = UserInfo.getUserId(),
            Current_Approval_Sequence__c = 10
        );
        Account account = createAccount('Non Quote Approval Target');
        insert account;

        QuApprovalRoutingAction.ApprovalStep currentStep = new QuApprovalRoutingAction.ApprovalStep();
        currentStep.sequence = 10;
        currentStep.persona = 'Solution Architect';
        currentStep.approverId = UserInfo.getUserId();

        QuApprovalRoutingAction.Response finalRouting = new QuApprovalRoutingAction.Response();
        finalRouting.stepsJson = JSON.serialize(new List<QuApprovalRoutingAction.ApprovalStep>{ currentStep });

        Test.startTest();
        QuoteApprovalHistoryController.applyReviewDecisionForTest(
            quote.Id,
            UserInfo.getUserId(),
            'Rejected',
            null
        );
        QuoteApprovalHistoryController.applyReviewDecisionForTest(
            account.Id,
            UserInfo.getUserId(),
            'Rejected',
            null
        );
        QuoteApprovalHistoryController.applyReviewDecisionForTest(
            null,
            UserInfo.getUserId(),
            'Rejected',
            null
        );
        QuoteApprovalHistoryController.applyReviewDecisionForTest(
            approvedQuote.Id,
            UserInfo.getUserId(),
            'Approved',
            finalRouting
        );
        Test.stopTest();

        Map<Id, Quote> updatedQuotes = new Map<Id, Quote>([
            SELECT Status, Approval_Status__c, Approval_Assigned_To__c, Current_Approval_Sequence__c
            FROM Quote
            WHERE Id IN :new Set<Id>{ quote.Id, approvedQuote.Id }
        ]);
        Quote updatedQuote = updatedQuotes.get(quote.Id);
        System.assertEquals('Rejected', updatedQuote.Status);
        System.assertEquals('Rejected', updatedQuote.Approval_Status__c);
        System.assertEquals(null, updatedQuote.Approval_Assigned_To__c);
        System.assertEquals(null, updatedQuote.Current_Approval_Sequence__c);

        Quote updatedApprovedQuote = updatedQuotes.get(approvedQuote.Id);
        System.assertEquals('Approved', updatedApprovedQuote.Status);
        System.assertEquals('Approved', updatedApprovedQuote.Approval_Status__c);
    }

    @IsTest
    static void reviewApprovalWorkItemForTestHandlesCompletedWorkItemRecovery() {
        Quote alreadyAdvancedQuote = createQuote();
        ApprovalWorkItem approvedWorkItem = (ApprovalWorkItem) JSON.deserialize(
            '{"Status":"Approved","AssignedToId":"' + UserInfo.getUserId() + '","RelatedRecordId":"' + alreadyAdvancedQuote.Id + '"}',
            ApprovalWorkItem.class
        );
        approvedWorkItem.AssignedToId = UserInfo.getUserId();
        approvedWorkItem.RelatedRecordId = alreadyAdvancedQuote.Id;

        Quote stuckQuote = createQuote();
        update new Quote(
            Id = stuckQuote.Id,
            Status = 'In Review',
            Approval_Status__c = 'Pending Approval',
            Approval_Assigned_To__c = UserInfo.getUserId(),
            Current_Approval_Sequence__c = 10
        );

        ApprovalWorkItem completedStuckWorkItem = (ApprovalWorkItem) JSON.deserialize(
            '{"Status":"Approved","AssignedToId":"' + UserInfo.getUserId() + '","RelatedRecordId":"' + stuckQuote.Id + '"}',
            ApprovalWorkItem.class
        );
        completedStuckWorkItem.AssignedToId = UserInfo.getUserId();
        completedStuckWorkItem.RelatedRecordId = stuckQuote.Id;

        QuApprovalRoutingAction.ApprovalStep finalStep = new QuApprovalRoutingAction.ApprovalStep();
        finalStep.sequence = 10;
        finalStep.persona = 'Solution Architect';
        finalStep.approverId = UserInfo.getUserId();

        QuApprovalRoutingAction.Response routing = new QuApprovalRoutingAction.Response();
        routing.stepsJson = JSON.serialize(new List<QuApprovalRoutingAction.ApprovalStep>{ finalStep });

        Test.startTest();
        QuoteApprovalHistoryController.reviewApprovalWorkItemForTest(
            approvedWorkItem,
            'Approved',
            'Already handled',
            true,
            null
        );
        QuoteApprovalHistoryController.reviewApprovalWorkItemForTest(
            completedStuckWorkItem,
            'Approved',
            'Recover completed work item',
            true,
            routing
        );
        Test.stopTest();

        Map<Id, Quote> quotes = new Map<Id, Quote>([
            SELECT Status, Approval_Status__c, Approval_Assigned_To__c
            FROM Quote
            WHERE Id IN :new Set<Id>{ alreadyAdvancedQuote.Id, stuckQuote.Id }
        ]);

        System.assertEquals('Draft', quotes.get(alreadyAdvancedQuote.Id).Status);
        System.assertEquals('Approved', quotes.get(stuckQuote.Id).Status);
        System.assertEquals('Approved', quotes.get(stuckQuote.Id).Approval_Status__c);
        System.assertEquals(null, quotes.get(stuckQuote.Id).Approval_Assigned_To__c);
    }

    @IsTest
    static void reviewApprovalWorkItemForTestSurfacesQuoteUpdateFailure() {
        ApprovalWorkItem workItem = (ApprovalWorkItem) JSON.deserialize(
            '{"Status":"Assigned","AssignedToId":"' + UserInfo.getUserId() + '"}',
            ApprovalWorkItem.class
        );
        workItem.AssignedToId = UserInfo.getUserId();
        workItem.RelatedRecordId = Id.valueOf('0Q0000000000001');

        Test.startTest();
        try {
            QuoteApprovalHistoryController.reviewApprovalWorkItemForTest(workItem, 'Rejected', 'Cannot approve', true, null);
            System.assert(false, 'Expected invalid quote update to be surfaced.');
        } catch (AuraHandledException expected) {
            System.assert(true, 'Expected quote status update exception.');
        }
        Test.stopTest();
    }

    @IsTest
    static void reviewApprovalWorkItemForTestAppliesReviewDecision() {
        Quote rejectedQuote = createQuote();
        update new Quote(
            Id = rejectedQuote.Id,
            Status = 'In Review',
            Approval_Status__c = 'Pending Approval',
            Approval_Assigned_To__c = UserInfo.getUserId(),
            Current_Approval_Sequence__c = 10
        );

        ApprovalWorkItem rejectedWorkItem = (ApprovalWorkItem) JSON.deserialize(
            '{"Status":"Assigned","AssignedToId":"' + UserInfo.getUserId() + '","RelatedRecordId":"' + rejectedQuote.Id + '"}',
            ApprovalWorkItem.class
        );
        rejectedWorkItem.AssignedToId = UserInfo.getUserId();
        rejectedWorkItem.RelatedRecordId = rejectedQuote.Id;

        Quote approvedQuote = createQuote();
        update new Quote(
            Id = approvedQuote.Id,
            Status = 'In Review',
            Approval_Status__c = 'Pending Approval',
            Approval_Assigned_To__c = UserInfo.getUserId(),
            Current_Approval_Sequence__c = 10
        );

        ApprovalWorkItem approvedWorkItem = (ApprovalWorkItem) JSON.deserialize(
            '{"Status":"Assigned","AssignedToId":"' + UserInfo.getUserId() + '","RelatedRecordId":"' + approvedQuote.Id + '"}',
            ApprovalWorkItem.class
        );
        approvedWorkItem.AssignedToId = UserInfo.getUserId();
        approvedWorkItem.RelatedRecordId = approvedQuote.Id;

        QuApprovalRoutingAction.ApprovalStep finalStep = new QuApprovalRoutingAction.ApprovalStep();
        finalStep.sequence = 10;
        finalStep.persona = 'Solution Architect';
        finalStep.approverId = UserInfo.getUserId();

        QuApprovalRoutingAction.Response routing = new QuApprovalRoutingAction.Response();
        routing.stepsJson = JSON.serialize(new List<QuApprovalRoutingAction.ApprovalStep>{ finalStep });

        Test.startTest();
        QuoteApprovalHistoryController.reviewApprovalWorkItemForTest(
            rejectedWorkItem,
            'Rejected',
            'Rejected from test',
            true,
            null
        );
        QuoteApprovalHistoryController.reviewApprovalWorkItemForTest(
            approvedWorkItem,
            'Approved',
            'Approved from test',
            true,
            routing
        );
        Test.stopTest();

        Map<Id, Quote> quotes = new Map<Id, Quote>([
            SELECT Status, Approval_Status__c, Approval_Assigned_To__c, Current_Approval_Sequence__c
            FROM Quote
            WHERE Id IN :new Set<Id>{ rejectedQuote.Id, approvedQuote.Id }
        ]);

        System.assertEquals('Rejected', quotes.get(rejectedQuote.Id).Status);
        System.assertEquals('Rejected', quotes.get(rejectedQuote.Id).Approval_Status__c);
        System.assertEquals(null, quotes.get(rejectedQuote.Id).Approval_Assigned_To__c);
        System.assertEquals(null, quotes.get(rejectedQuote.Id).Current_Approval_Sequence__c);

        System.assertEquals('Approved', quotes.get(approvedQuote.Id).Status);
        System.assertEquals('Approved', quotes.get(approvedQuote.Id).Approval_Status__c);
        System.assertEquals(null, quotes.get(approvedQuote.Id).Approval_Assigned_To__c);
        System.assertEquals(null, quotes.get(approvedQuote.Id).Current_Approval_Sequence__c);
    }

    @IsTest
    static void reviewApprovalWorkItemForTestRunsStandardReviewTestPath() {
        Quote quote = createQuote();
        ApprovalWorkItem workItem = (ApprovalWorkItem) JSON.deserialize(
            '{"Status":"Assigned","AssignedToId":"' + UserInfo.getUserId() + '","RelatedRecordId":"' + quote.Id + '"}',
            ApprovalWorkItem.class
        );
        workItem.AssignedToId = UserInfo.getUserId();

        Test.startTest();
        QuoteApprovalHistoryController.reviewApprovalWorkItemForTest(
            workItem,
            'Rejected',
            'Rejected through standard review test path',
            false,
            null
        );
        Test.stopTest();

        Quote updatedQuote = [
            SELECT Status, Approval_Status__c
            FROM Quote
            WHERE Id = :quote.Id
        ];
        System.assertEquals('Rejected', updatedQuote.Status);
        System.assertEquals('Rejected', updatedQuote.Approval_Status__c);
    }

    @IsTest
    static void reviewApprovalWorkItemForTestBlocksNonAssignedNonAdminUser() {
        Profile standardProfile = [
            SELECT Id
            FROM Profile
            WHERE UserType = 'Standard'
            AND PermissionsModifyAllData = false
            LIMIT 1
        ];
        User approver = new User(
            FirstName = 'Assigned',
            LastName = 'Approver',
            Alias = 'aaprv',
            Email = 'assigned.approver@example.com',
            Username = 'assigned.approver.' + System.now().getTime() + '@example.com',
            CommunityNickname = 'assignedapprover' + System.now().getTime(),
            ProfileId = standardProfile.Id,
            TimeZoneSidKey = 'Asia/Kolkata',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US'
        );
        insert approver;

        User reviewer = new User(
            FirstName = 'Wrong',
            LastName = 'Reviewer',
            Alias = 'wrev',
            Email = 'wrong.reviewer@example.com',
            Username = 'wrong.reviewer.' + System.now().getTime() + '@example.com',
            CommunityNickname = 'wrongreviewer' + System.now().getTime(),
            ProfileId = standardProfile.Id,
            TimeZoneSidKey = 'Asia/Kolkata',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US'
        );
        insert reviewer;

        Quote quote = createQuote();
        ApprovalWorkItem workItem = (ApprovalWorkItem) JSON.deserialize(
            '{"Status":"Assigned","AssignedToId":"' + approver.Id + '","RelatedRecordId":"' + quote.Id + '"}',
            ApprovalWorkItem.class
        );
        workItem.AssignedToId = approver.Id;
        workItem.RelatedRecordId = quote.Id;

        System.runAs(reviewer) {
            Test.startTest();
            try {
                QuoteApprovalHistoryController.reviewApprovalWorkItemForTest(
                    workItem,
                    'Approved',
                    'Should be blocked',
                    true,
                    null
                );
                System.assert(false, 'Expected non-assigned non-admin reviewer to be blocked.');
            } catch (AuraHandledException expected) {
                System.assert(true, 'Expected permission exception.');
            }
            Test.stopTest();
        }
    }

    @IsTest
    static void delegatedApproverCanReviewAssignedWorkItem() {
        Profile standardProfile = [
            SELECT Id
            FROM Profile
            WHERE UserType = 'Standard'
            AND PermissionsModifyAllData = false
            LIMIT 1
        ];
        String suffix = uniqueSuffix();
        User delegateApprover = new User(
            FirstName = 'Delegate',
            LastName = 'Reviewer',
            Alias = 'drev',
            Email = 'delegate.reviewer.' + suffix + '@example.com',
            Username = 'delegate.reviewer.' + suffix + '@example.com',
            CommunityNickname = 'delegatereviewer' + suffix,
            ProfileId = standardProfile.Id,
            TimeZoneSidKey = 'Asia/Kolkata',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US'
        );
        insert delegateApprover;

        User assignedApprover = new User(
            FirstName = 'Assigned',
            LastName = 'With Delegate',
            Alias = 'awdel',
            Email = 'assigned.with.delegate.' + suffix + '@example.com',
            Username = 'assigned.with.delegate.' + suffix + '@example.com',
            CommunityNickname = 'assignedwithdelegate' + suffix,
            ProfileId = standardProfile.Id,
            TimeZoneSidKey = 'Asia/Kolkata',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            DelegatedApproverId = delegateApprover.Id
        );
        insert assignedApprover;

        Quote quote = createQuote();
        update new Quote(
            Id = quote.Id,
            Status = 'In Review',
            Approval_Status__c = 'Pending Approval',
            Approval_Assigned_To__c = assignedApprover.Id,
            Current_Approval_Sequence__c = 10
        );

        ApprovalWorkItem workItem = (ApprovalWorkItem) JSON.deserialize(
            '{"Status":"Assigned","AssignedToId":"' + assignedApprover.Id + '","RelatedRecordId":"' + quote.Id + '"}',
            ApprovalWorkItem.class
        );
        workItem.AssignedToId = assignedApprover.Id;
        workItem.RelatedRecordId = quote.Id;

        QuApprovalRoutingAction.ApprovalStep finalStep = new QuApprovalRoutingAction.ApprovalStep();
        finalStep.sequence = 10;
        finalStep.persona = 'Solution Architect';
        finalStep.approverId = assignedApprover.Id;

        QuApprovalRoutingAction.Response routing = new QuApprovalRoutingAction.Response();
        routing.stepsJson = JSON.serialize(new List<QuApprovalRoutingAction.ApprovalStep>{ finalStep });

        System.runAs(delegateApprover) {
            Test.startTest();
            QuoteApprovalHistoryController.reviewApprovalWorkItemForTest(
                workItem,
                'Approved',
                'Delegate approved',
                true,
                routing
            );
            Test.stopTest();
        }

        Quote updatedQuote = [
            SELECT Status, Approval_Status__c, Approval_Assigned_To__c, Current_Approval_Sequence__c
            FROM Quote
            WHERE Id = :quote.Id
        ];
        System.assertEquals('Approved', updatedQuote.Status);
        System.assertEquals('Approved', updatedQuote.Approval_Status__c);
        System.assertEquals(null, updatedQuote.Approval_Assigned_To__c);
        System.assertEquals(null, updatedQuote.Current_Approval_Sequence__c);
    }

    @IsTest
    static void workItemStatusSyncHandlesStandardApprovalAndRecall() {
        Quote approvedQuote = createQuote();
        Quote recalledQuote = createQuote();
        update new List<Quote>{
            new Quote(
                Id = approvedQuote.Id,
                Status = 'In Review',
                Approval_Status__c = 'Pending Approval',
                Approval_Assigned_To__c = UserInfo.getUserId(),
                Current_Approval_Sequence__c = 10,
                Current_Approver__c = UserInfo.getUserId()
            ),
            new Quote(
                Id = recalledQuote.Id,
                Status = 'In Review',
                Approval_Status__c = 'Pending Approval',
                Approval_Assigned_To__c = UserInfo.getUserId(),
                Current_Approval_Sequence__c = 10,
                Current_Approver__c = UserInfo.getUserId()
            )
        };

        ApprovalWorkItem oldApprovedWorkItem = (ApprovalWorkItem) JSON.deserialize(
            '{"Id":"9jR000000000101","Status":"Assigned","AssignedToId":"' + UserInfo.getUserId() + '","RelatedRecordId":"' + approvedQuote.Id + '"}',
            ApprovalWorkItem.class
        );
        ApprovalWorkItem newApprovedWorkItem = (ApprovalWorkItem) JSON.deserialize(
            '{"Id":"9jR000000000101","Status":"Approved","AssignedToId":"' + UserInfo.getUserId() + '","RelatedRecordId":"' + approvedQuote.Id + '"}',
            ApprovalWorkItem.class
        );
        ApprovalWorkItem oldRecalledWorkItem = (ApprovalWorkItem) JSON.deserialize(
            '{"Id":"9jR000000000102","Status":"Assigned","AssignedToId":"' + UserInfo.getUserId() + '","RelatedRecordId":"' + recalledQuote.Id + '"}',
            ApprovalWorkItem.class
        );
        ApprovalWorkItem newRecalledWorkItem = (ApprovalWorkItem) JSON.deserialize(
            '{"Id":"9jR000000000102","Status":"Recalled","AssignedToId":"' + UserInfo.getUserId() + '","RelatedRecordId":"' + recalledQuote.Id + '"}',
            ApprovalWorkItem.class
        );

        Test.startTest();
        QuoteApprovalHistoryController.syncReviewedWorkItems(
            new List<ApprovalWorkItem>{ newApprovedWorkItem, newRecalledWorkItem },
            new Map<Id, ApprovalWorkItem>{
                oldApprovedWorkItem.Id => oldApprovedWorkItem,
                oldRecalledWorkItem.Id => oldRecalledWorkItem
            }
        );
        Test.stopTest();

        Map<Id, Quote> quotesById = new Map<Id, Quote>([
            SELECT Status, Approval_Status__c, Approval_Assigned_To__c, Current_Approval_Sequence__c, Current_Approver__c
            FROM Quote
            WHERE Id IN :new Set<Id>{ approvedQuote.Id, recalledQuote.Id }
        ]);

        System.assertEquals('Approved', quotesById.get(approvedQuote.Id).Status);
        System.assertEquals('Approved', quotesById.get(approvedQuote.Id).Approval_Status__c);
        System.assertEquals(null, quotesById.get(approvedQuote.Id).Approval_Assigned_To__c);
        System.assertEquals(null, quotesById.get(approvedQuote.Id).Current_Approval_Sequence__c);

        System.assertEquals('Draft', quotesById.get(recalledQuote.Id).Status);
        System.assertEquals(null, quotesById.get(recalledQuote.Id).Approval_Status__c);
        System.assertEquals(null, quotesById.get(recalledQuote.Id).Approval_Assigned_To__c);
        System.assertEquals(null, quotesById.get(recalledQuote.Id).Current_Approval_Sequence__c);
        System.assertEquals(null, quotesById.get(recalledQuote.Id).Current_Approver__c);
    }

    @IsTest
    static void rowBuilderUsesSubmissionFallbacksAndAdminReviewFlag() {
        Quote quote = createQuote();
        Id submissionId = Id.valueOf('9iP000000000008');
        ApprovalSubmission submission = (ApprovalSubmission) JSON.deserialize(
            '{"Name":"AS-FALLBACK","Status":"InProgress","Comments":"Submitted fallback comment","CreatedDate":"2026-05-14T10:03:00.000Z"}',
            ApprovalSubmission.class
        );
        submission.Id = submissionId;

        ApprovalWorkItem workItem = (ApprovalWorkItem) JSON.deserialize(
            '{"Name":"AWI-FALLBACK","Status":"Assigned","ApprovalConditionName":"Fallback Stage","CreatedDate":"2026-05-14T10:04:00.000Z"}',
            ApprovalWorkItem.class
        );
        workItem.AssignedToId = UserInfo.getUserId();
        workItem.ApprovalSubmissionId = submissionId;

        Test.startTest();
        QuoteApprovalHistoryController.ApprovalHistoryRow row =
            QuoteApprovalHistoryController.buildWorkItemRow(
                quote,
                workItem,
                submission,
                workItem,
                new Map<Id, String>(),
                new Map<Id, String>(),
                true
            );
        Test.stopTest();

        System.assertEquals('AS-FALLBACK', row.approvalSubmissionName);
        System.assertEquals('InProgress', row.submissionStatus);
        System.assertEquals('Fallback Stage', row.approvalStageName);
        System.assertEquals('Submitted fallback comment', row.displayComments);
        System.assertEquals(true, row.canReview);
    }

    @IsTest
    static void historySorterOrdersNewestRowsFirstAndNullDatesLast() {
        Quote quote = createQuote();
        ApprovalSubmission newestSubmission = (ApprovalSubmission) JSON.deserialize(
            '{"Name":"AS-NEWEST","Status":"Approved","Comments":"Newest","CreatedDate":"2026-05-15T10:00:00.000Z"}',
            ApprovalSubmission.class
        );
        newestSubmission.Id = Id.valueOf('9iP000000000003');
        ApprovalSubmission oldestSubmission = (ApprovalSubmission) JSON.deserialize(
            '{"Name":"AS-OLDEST","Status":"Approved","Comments":"Oldest","CreatedDate":"2026-05-14T10:00:00.000Z"}',
            ApprovalSubmission.class
        );
        oldestSubmission.Id = Id.valueOf('9iP000000000004');
        ApprovalSubmission nullDateSubmission = (ApprovalSubmission) JSON.deserialize(
            '{"Name":"AS-NO-DATE","Status":"Approved","Comments":"No date"}',
            ApprovalSubmission.class
        );
        nullDateSubmission.Id = Id.valueOf('9iP000000000005');
        ApprovalSubmission sameDateSubmission = (ApprovalSubmission) JSON.deserialize(
            '{"Name":"AS-SAME-DATE","Status":"Approved","Comments":"Same date","CreatedDate":"2026-05-14T10:00:00.000Z"}',
            ApprovalSubmission.class
        );
        sameDateSubmission.Id = Id.valueOf('9iP000000000007');

        Test.startTest();
        List<QuoteApprovalHistoryController.ApprovalHistoryRow> rows =
            QuoteApprovalHistoryController.buildHistoryRowsForTest(
                quote,
                new List<ApprovalWorkItem>(),
                new List<ApprovalSubmission>{ oldestSubmission, nullDateSubmission, newestSubmission, sameDateSubmission },
                new Map<Id, String>(),
                new Map<Id, String>(),
                false
            );
        List<QuoteApprovalHistoryController.ApprovalHistoryRow> sameDateRows =
            QuoteApprovalHistoryController.buildHistoryRowsForTest(
                quote,
                new List<ApprovalWorkItem>(),
                new List<ApprovalSubmission>{ oldestSubmission, sameDateSubmission },
                new Map<Id, String>(),
                new Map<Id, String>(),
                false
            );
        Test.stopTest();

        System.assertEquals('AS-NEWEST', rows[0].approvalSubmissionName);
        System.assertEquals('AS-OLDEST', rows[1].approvalSubmissionName);
        System.assertEquals('AS-NO-DATE', rows[3].approvalSubmissionName);
        System.assertEquals(2, sameDateRows.size(), 'Same created dates should sort without error.');
    }

    @IsTest
    static void roleLookupHelpersReturnConfiguredRoles() {
        Quote quote = createQuote();
        Boolean teamMemberCreated = createOpportunityTeamMember(
            quote.OpportunityId,
            UserInfo.getUserId(),
            'Solution Architect'
        );

        Test.startTest();
        Map<Id, String> opportunityRoles = QuoteApprovalHistoryController.getOpportunityTeamRoles(
            quote.OpportunityId,
            new Set<Id>{ UserInfo.getUserId() }
        );
        Map<Id, String> noOpportunityRoles = QuoteApprovalHistoryController.getOpportunityTeamRoles(
            null,
            new Set<Id>{ UserInfo.getUserId() }
        );
        Map<Id, String> userRoles = QuoteApprovalHistoryController.getUserRoles(
            new Set<Id>{ UserInfo.getUserId() }
        );
        Map<Id, String> noUserRoles = QuoteApprovalHistoryController.getUserRoles(new Set<Id>());
        Test.stopTest();

        if (teamMemberCreated) {
            System.assertEquals('Solution Architect', opportunityRoles.get(UserInfo.getUserId()));
        } else {
            System.assertEquals(0, opportunityRoles.size());
        }
        System.assertEquals(0, noOpportunityRoles.size());
        System.assertNotEquals(null, userRoles, 'User role lookup should return a map.');
        System.assertEquals(0, noUserRoles.size());
    }

    @IsTest
    static void userRoleLookupReturnsConfiguredUserRoleName() {
        Profile profile = [
            SELECT Id
            FROM Profile
            WHERE Id = :UserInfo.getProfileId()
            LIMIT 1
        ];
        UserRole role = new UserRole(
            Name = 'Approval Test CFO',
            DeveloperName = 'Approval_Test_CFO'
        );
        insert role;

        User approver = new User(
            FirstName = 'Approval',
            LastName = 'Role User',
            Alias = 'arole',
            Email = 'approval.role.user@example.com',
            Username = 'approval.role.user.' + System.now().getTime() + '@example.com',
            CommunityNickname = 'approvalrole' + System.now().getTime(),
            ProfileId = profile.Id,
            TimeZoneSidKey = 'Asia/Kolkata',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            UserRoleId = role.Id
        );
        insert approver;

        Test.startTest();
        Map<Id, String> userRoles = QuoteApprovalHistoryController.getUserRoles(new Set<Id>{ approver.Id });
        Test.stopTest();

        System.assertEquals('Approval Test CFO', userRoles.get(approver.Id));
    }

    private static Quote createQuote() {
        String suffix = uniqueSuffix();
        Account account = createAccount('Approval History Account ' + suffix);
        Database.insert(account, duplicateRuleOptions());

        Contact contact = new Contact(
            FirstName = 'Approval',
            LastName = 'History ' + suffix,
            AccountId = account.Id,
            Email = 'approval.history.' + suffix + '@example.com',
            Phone = '555-0100',
            Role__c = 'Signatory',
            Title = 'Approver'
        );
        insert contact;

        Opportunity opportunity = new Opportunity(
            Name = 'Approval History Opportunity ' + suffix,
            AccountId = account.Id,
            Primary_Contact__c = contact.Id,
            StageName = 'Identify',
            CloseDate = Date.today().addDays(30)
        );
        insert opportunity;

        Quote quote = new Quote(
            Name = 'Approval History Quote ' + suffix,
            OpportunityId = opportunity.Id,
            ContactId = contact.Id,
            Pricebook2Id = Test.getStandardPricebookId(),
            Status = 'Draft'
        );
        insert quote;
        return quote;
    }

    private static Boolean createOpportunityTeamMember(Id opportunityId, Id userId, String teamMemberRole) {
        if (!Schema.getGlobalDescribe().containsKey('OpportunityTeamMember')) {
            return false;
        }

        SObject teamMember = Schema.getGlobalDescribe().get('OpportunityTeamMember').newSObject();
        teamMember.put('OpportunityId', opportunityId);
        teamMember.put('UserId', userId);
        teamMember.put('TeamMemberRole', teamMemberRole);
        teamMember.put('OpportunityAccessLevel', 'Read');
        insert teamMember;
        return true;
    }

    private static String uniqueSuffix() {
        return String.valueOf(Math.abs(Crypto.getRandomInteger()));
    }

    private static Database.DMLOptions duplicateRuleOptions() {
        Database.DMLOptions options = new Database.DMLOptions();
        options.DuplicateRuleHeader.allowSave = true;
        return options;
    }

    private static Account createAccount(String accountName) {
        return new Account(
            Name = accountName,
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
    }
}