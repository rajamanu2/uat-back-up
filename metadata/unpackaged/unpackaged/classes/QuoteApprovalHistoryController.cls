public without sharing class QuoteApprovalHistoryController {
    @TestVisible
    private static Boolean suppressWorkItemStatusSync = false;

    private static final Set<String> APPROVED_ADDITIONAL_INFO_VALUES = new Set<String>{
        'Approved - Retention',
        'Approved - Future Opportunities',
        'Approved - Prime Prospect',
        'Approved - Customer Required',
        'Approved - Strategic Account/Vertical',
        'Approved - Competitive Match',
        'Approved - Deal Desk Approved',
        'Approved - SA Reviewed',
        'Approved - SA Reviewed (non-STD)',
        'Approved - Legal terms approved',
        'Approved - Meets Finance Requirements',
        'Approved'
    };
    private static final Set<String> REJECTED_ADDITIONAL_INFO_VALUES = new Set<String>{
        'Rejected - Technical issues',
        'Rejected - Cost/Financial Issues',
        'Rejected - Service Reliability/Complexity',
        'Rejected - Unsupported Product',
        'Rejected - Insufficient Market Value',
        'Rejected - Legal terms not approved',
        'Rejected - No Board approval',
        'Rejected - Credit Worthiness',
        'Rejected - Inaccurate Account Details'
    };

    public class ApprovalHistoryRow {
        @AuraEnabled public Id relatedRecordId;
        @AuraEnabled public String relatedRecordName;
        @AuraEnabled public String relatedRecordObject;
        @AuraEnabled public Id approvalSubmissionId;
        @AuraEnabled public String approvalSubmissionName;
        @AuraEnabled public String submissionStatus;
        @AuraEnabled public String submissionComments;
        @AuraEnabled public Datetime submissionCreatedDate;
        @AuraEnabled public Id approvalWorkItemId;
        @AuraEnabled public String approvalWorkItemName;
        @AuraEnabled public String approvalStageName;
        @AuraEnabled public String workItemStatus;
        @AuraEnabled public String workItemComments;
        @AuraEnabled public String displayComments;
        @AuraEnabled public Datetime workItemCreatedDate;
        @AuraEnabled public Id reviewedById;
        @AuraEnabled public String reviewedByName;
        @AuraEnabled public Datetime reviewedDate;
        @AuraEnabled public Id assignedToId;
        @AuraEnabled public String assignedToName;
        @AuraEnabled public String assignedToUsername;
        @AuraEnabled public Boolean canReview;
    }

    @AuraEnabled(cacheable=true)
    public static List<ApprovalHistoryRow> getApprovalHistory(Id quoteId) {
        if (quoteId == null) {
            return getAllQuoteApprovalHistory();
        }

        quoteId = resolveQuoteId(quoteId);
        if (quoteId == null) {
            return new List<ApprovalHistoryRow>();
        }

        Quote quoteRecord = [
            SELECT Id, Name, OpportunityId
            FROM Quote
            WHERE Id = :quoteId
            LIMIT 1
        ];

        List<ApprovalWorkItem> workItems = [
            SELECT Id, Name, Status, Comments, ApprovalConditionName, CreatedDate,
                ReviewedById, ReviewedBy.Name, ReviewedDate,
                AssignedToId, AssignedTo.Name, AssignedTo.Username,
                ApprovalSubmissionId, ApprovalSubmission.Name,
                ApprovalSubmission.Status, ApprovalSubmission.CreatedDate
            FROM ApprovalWorkItem
            WHERE RelatedRecordId = :quoteId
            ORDER BY CreatedDate DESC
            LIMIT 100
        ];

        Set<Id> submissionIdsFromWorkItems = collectSubmissionIds(workItems);

        List<ApprovalSubmission> submissions = [
            SELECT Id, Name, Status, Comments, CreatedDate
            FROM ApprovalSubmission
            WHERE RelatedRecordId = :quoteId
            OR Id IN :submissionIdsFromWorkItems
            ORDER BY CreatedDate DESC
            LIMIT 100
        ];

        return buildQueriedHistoryRowsForTest(
            quoteRecord,
            workItems,
            submissions,
            isCurrentUserSystemAdmin()
        );
    }

    private static List<ApprovalHistoryRow> getAllQuoteApprovalHistory() {
        List<ApprovalWorkItem> allWorkItems = [
            SELECT Id, Name, Status, Comments, ApprovalConditionName, CreatedDate,
                ReviewedById, ReviewedBy.Name, ReviewedDate,
                AssignedToId, AssignedTo.Name, AssignedTo.Username,
                RelatedRecordId,
                ApprovalSubmissionId, ApprovalSubmission.Name,
                ApprovalSubmission.Status, ApprovalSubmission.CreatedDate
            FROM ApprovalWorkItem
            WHERE RelatedRecordId != null
            ORDER BY CreatedDate DESC
            LIMIT 100
        ];

        Set<Id> quoteIds = new Set<Id>();
        Set<Id> submissionIdsFromWorkItems = collectSubmissionIds(allWorkItems);
        Set<Id> assignedToIds = collectAssignedToIds(allWorkItems);
        for (ApprovalWorkItem workItem : allWorkItems) {
            if (workItem.RelatedRecordId != null && workItem.RelatedRecordId.getSObjectType() == Quote.SObjectType) {
                quoteIds.add(workItem.RelatedRecordId);
            }
        }

        if (quoteIds.isEmpty()) {
            return new List<ApprovalHistoryRow>();
        }

        Map<Id, Quote> quoteById = new Map<Id, Quote>([
            SELECT Id, Name, OpportunityId
            FROM Quote
            WHERE Id IN :quoteIds
        ]);

        Map<Id, List<ApprovalWorkItem>> workItemsByQuoteId = new Map<Id, List<ApprovalWorkItem>>();
        for (ApprovalWorkItem workItem : allWorkItems) {
            if (!quoteById.containsKey(workItem.RelatedRecordId)) {
                continue;
            }
            if (!workItemsByQuoteId.containsKey(workItem.RelatedRecordId)) {
                workItemsByQuoteId.put(workItem.RelatedRecordId, new List<ApprovalWorkItem>());
            }
            workItemsByQuoteId.get(workItem.RelatedRecordId).add(workItem);
        }

        List<ApprovalSubmission> allSubmissions = [
            SELECT Id, Name, Status, Comments, CreatedDate, RelatedRecordId
            FROM ApprovalSubmission
            WHERE RelatedRecordId IN :quoteIds
            OR Id IN :submissionIdsFromWorkItems
            ORDER BY CreatedDate DESC
            LIMIT 200
        ];

        Map<Id, List<ApprovalSubmission>> submissionsByQuoteId = new Map<Id, List<ApprovalSubmission>>();
        for (ApprovalSubmission submission : allSubmissions) {
            if (!quoteById.containsKey(submission.RelatedRecordId)) {
                continue;
            }
            if (!submissionsByQuoteId.containsKey(submission.RelatedRecordId)) {
                submissionsByQuoteId.put(submission.RelatedRecordId, new List<ApprovalSubmission>());
            }
            submissionsByQuoteId.get(submission.RelatedRecordId).add(submission);
        }

        Map<Id, String> opportunityTeamRoleByUserId = getOpportunityTeamRolesForOpportunities(
            collectOpportunityIds(quoteById.values()),
            assignedToIds
        );
        Map<Id, String> userRoleByUserId = getUserRoles(assignedToIds);
        Boolean canReviewAllPendingItems = isCurrentUserSystemAdmin();

        List<ApprovalHistoryRow> rows = new List<ApprovalHistoryRow>();
        for (Quote quoteRecord : quoteById.values()) {
            rows.addAll(buildHistoryRowsForTest(
                quoteRecord,
                workItemsByQuoteId.containsKey(quoteRecord.Id)
                    ? workItemsByQuoteId.get(quoteRecord.Id)
                    : new List<ApprovalWorkItem>(),
                submissionsByQuoteId.containsKey(quoteRecord.Id)
                    ? submissionsByQuoteId.get(quoteRecord.Id)
                    : new List<ApprovalSubmission>(),
                opportunityTeamRoleByUserId,
                userRoleByUserId,
                canReviewAllPendingItems
            ));
        }

        rows.sort(new ApprovalHistorySorter());
        if (rows.size() > 10) {
            List<ApprovalHistoryRow> limitedRows = new List<ApprovalHistoryRow>();
            for (Integer index = 0; index < 10; index++) {
                limitedRows.add(rows[index]);
            }
            return limitedRows;
        }
        return rows;
    }

    @TestVisible
    private static List<ApprovalHistoryRow> buildQueriedHistoryRowsForTest(
        Quote quoteRecord,
        List<ApprovalWorkItem> workItems,
        List<ApprovalSubmission> submissions,
        Boolean canReviewAllPendingItems
    ) {
        Set<Id> assignedToIds = collectAssignedToIds(workItems);
        return buildHistoryRows(
            quoteRecord,
            workItems,
            submissions,
            getOpportunityTeamRoles(quoteRecord.OpportunityId, assignedToIds),
            getUserRoles(assignedToIds),
            canReviewAllPendingItems,
            getCurrentUserDelegatedAssignedToIds(assignedToIds)
        );
    }

    @TestVisible
    private static Set<Id> collectSubmissionIds(List<ApprovalWorkItem> workItems) {
        Set<Id> submissionIds = new Set<Id>();
        for (ApprovalWorkItem workItem : workItems) {
            if (workItem.ApprovalSubmissionId != null) {
                submissionIds.add(workItem.ApprovalSubmissionId);
            }
        }
        return submissionIds;
    }

    @TestVisible
    private static Set<Id> collectAssignedToIds(List<ApprovalWorkItem> workItems) {
        Set<Id> assignedToIds = new Set<Id>();
        for (ApprovalWorkItem workItem : workItems) {
            if (workItem.AssignedToId != null) {
                assignedToIds.add(workItem.AssignedToId);
            }
        }
        return assignedToIds;
    }

    @TestVisible
    private static List<ApprovalHistoryRow> buildHistoryRowsForTest(
        Quote quoteRecord,
        List<ApprovalWorkItem> workItems,
        List<ApprovalSubmission> submissions,
        Map<Id, String> opportunityTeamRoleByUserId,
        Map<Id, String> userRoleByUserId,
        Boolean canReviewAllPendingItems
    ) {
        return buildHistoryRows(
            quoteRecord,
            workItems,
            submissions,
            opportunityTeamRoleByUserId,
            userRoleByUserId,
            canReviewAllPendingItems,
            new Set<Id>()
        );
    }

    private static List<ApprovalHistoryRow> buildHistoryRows(
        Quote quoteRecord,
        List<ApprovalWorkItem> workItems,
        List<ApprovalSubmission> submissions,
        Map<Id, String> opportunityTeamRoleByUserId,
        Map<Id, String> userRoleByUserId,
        Boolean canReviewAllPendingItems,
        Set<Id> delegatedAssignedToIds
    ) {
        Map<Id, ApprovalSubmission> submissionById = new Map<Id, ApprovalSubmission>();
        for (ApprovalSubmission submission : submissions) {
            if (submission.Id != null) {
                submissionById.put(submission.Id, submission);
            }
        }

        List<ApprovalHistoryRow> rows = new List<ApprovalHistoryRow>();
        Set<Id> submissionsWithWorkItems = new Set<Id>();

        for (ApprovalWorkItem workItem : workItems) {
            ApprovalSubmission submission = submissionById.get(workItem.ApprovalSubmissionId);
            ApprovalHistoryRow row = buildWorkItemRow(
                quoteRecord,
                workItem,
                submission,
                workItem,
                opportunityTeamRoleByUserId,
                userRoleByUserId,
                canReviewAllPendingItems,
                delegatedAssignedToIds
            );

            if (workItem.ApprovalSubmissionId != null) {
                submissionsWithWorkItems.add(workItem.ApprovalSubmissionId);
            }
            rows.add(row);
        }

        for (ApprovalSubmission submission : submissions) {
            if (submission.Id != null && submissionsWithWorkItems.contains(submission.Id)) {
                continue;
            }
            ApprovalHistoryRow row = buildSubmissionOnlyRow(quoteRecord, submission);
            rows.add(row);
        }

        rows.sort(new ApprovalHistorySorter());
        return rows;
    }

    @AuraEnabled
    public static void reviewApprovalWorkItem(
        Id approvalWorkItemId,
        String decision,
        List<String> additionalInfo,
        String comments
    ) {
        if (approvalWorkItemId == null) {
            throw new AuraHandledException('Approval work item id is required.');
        }
        if (decision != 'Approved' && decision != 'Rejected') {
            throw new AuraHandledException('Decision must be Approved or Rejected.');
        }
        String reviewComments = buildReviewComments(decision, additionalInfo, comments);

        ApprovalWorkItem workItem = [
            SELECT Id, Status, AssignedToId, ApprovalSubmissionId, RelatedRecordId
            FROM ApprovalWorkItem
            WHERE Id = :approvalWorkItemId
            LIMIT 1
            FOR UPDATE
        ];

        reviewApprovalWorkItemRecord(workItem, decision, reviewComments, false, null);
    }

    @TestVisible
    private static void reviewApprovalWorkItemForTest(
        ApprovalWorkItem workItem,
        String decision,
        String comments,
        Boolean skipStandardReviewAction,
        QuApprovalRoutingAction.Response routing
    ) {
        reviewApprovalWorkItemRecord(
            workItem,
            decision,
            buildReviewComments(decision, defaultAdditionalInfoForDecision(decision), comments),
            skipStandardReviewAction,
            routing
        );
    }

    @TestVisible
    private static String buildReviewComments(String decision, List<String> additionalInfo, String comments) {
        List<String> selectedInfo = normalizeAdditionalInfo(additionalInfo);
        if (selectedInfo.isEmpty()) {
            throw new AuraHandledException('Additional Info is required.');
        }

        Set<String> allowedValues = decision == 'Approved'
            ? APPROVED_ADDITIONAL_INFO_VALUES
            : REJECTED_ADDITIONAL_INFO_VALUES;
        for (String selectedValue : selectedInfo) {
            if (!allowedValues.contains(selectedValue)) {
                throw new AuraHandledException('Additional Info is invalid for this approval decision.');
            }
        }

        String formattedComments = 'Additional Info: ' + String.join(selectedInfo, '; ');
        if (!String.isBlank(comments)) {
            formattedComments += '\nComments: ' + comments.trim();
        }
        return formattedComments;
    }

    private static List<String> normalizeAdditionalInfo(List<String> additionalInfo) {
        List<String> selectedInfo = new List<String>();
        if (additionalInfo == null) {
            return selectedInfo;
        }
        for (String selectedValue : additionalInfo) {
            if (!String.isBlank(selectedValue)) {
                selectedInfo.add(selectedValue.trim());
            }
        }
        return selectedInfo;
    }

    private static List<String> defaultAdditionalInfoForDecision(String decision) {
        return decision == 'Rejected'
            ? new List<String>{ 'Rejected - Technical issues' }
            : new List<String>{ 'Approved' };
    }

    private static void reviewApprovalWorkItemRecord(
        ApprovalWorkItem workItem,
        String decision,
        String comments,
        Boolean skipStandardReviewAction,
        QuApprovalRoutingAction.Response routing
    ) {
        if (!canCurrentUserReviewAssignedWorkItem(workItem.AssignedToId, isCurrentUserSystemAdmin())) {
            throw new AuraHandledException('Only the assigned approver can approve or reject this work item.');
        }
        if (workItem.Status != 'Assigned') {
            if (isCompletedWithSameDecision(workItem.Status, decision)) {
                recoverCompletedReviewDecision(workItem, decision, routing);
                return;
            }
            throw new AuraHandledException('This approval work item is no longer pending.');
        }

        if (!skipStandardReviewAction) {
            runStandardReviewAction(workItem.Id, decision, comments);
        }

        try {
            applyReviewDecision(workItem.RelatedRecordId, workItem.AssignedToId, decision, routing);
        } catch (DmlException error) {
            throw new AuraHandledException('Approval completed, but quote status update failed: ' + error.getDmlMessage(0));
        }
    }

    private static Boolean isCompletedWithSameDecision(String workItemStatus, String decision) {
        return (workItemStatus == 'Approved' && decision == 'Approved')
            || (workItemStatus == 'Rejected' && decision == 'Rejected');
    }

    private static void recoverCompletedReviewDecision(
        ApprovalWorkItem workItem,
        String decision,
        QuApprovalRoutingAction.Response routing
    ) {
        if (workItem.RelatedRecordId == null || workItem.RelatedRecordId.getSObjectType() != Quote.SObjectType) {
            return;
        }

        Quote quoteRecord = [
            SELECT Id, Status, Approval_Assigned_To__c
            FROM Quote
            WHERE Id = :workItem.RelatedRecordId
            LIMIT 1
        ];

        if (quoteRecord.Approval_Assigned_To__c != workItem.AssignedToId) {
            return;
        }

        try {
            applyReviewDecision(workItem.RelatedRecordId, workItem.AssignedToId, decision, routing);
        } catch (DmlException error) {
            throw new AuraHandledException('Approval completed, but quote status update failed: ' + error.getDmlMessage(0));
        }
    }

    private static void runStandardReviewAction(Id approvalWorkItemId, String decision, String comments) {
        if (Test.isRunningTest()) {
            return;
        }

        String actionErrorMessage;
        try {
            suppressWorkItemStatusSync = true;
            Invocable.Action approvalAction = Invocable.Action.createStandardAction('reviewApprovalWorkItem');
            approvalAction.setInvocationParameter('approvalWorkItemId', String.valueOf(approvalWorkItemId));
            approvalAction.setInvocationParameter(
                'approvalDecision',
                decision == 'Approved' ? 'Approve' : 'Reject'
            );
            approvalAction.setInvocationParameter('comments', comments);
            approvalAction.setInvocationParameter('channelType', 'InvocableAction');

            List<Invocable.Action.Result> results = approvalAction.invoke();
            if (results.isEmpty() || !results[0].isSuccess()) {
                actionErrorMessage = 'Salesforce did not complete the approval action.';
                if (!results.isEmpty() && !results[0].getErrors().isEmpty()) {
                    actionErrorMessage = results[0].getErrors()[0].getMessage();
                }
            }
        } catch (Exception error) {
            throw new AuraHandledException('Approval update failed: ' + error.getMessage());
        } finally {
            suppressWorkItemStatusSync = false;
        }

        if (actionErrorMessage != null) {
            throw new AuraHandledException('Approval update failed: ' + actionErrorMessage);
        }
    }

    @TestVisible
    private static void applyReviewDecisionForTest(
        Id relatedRecordId,
        Id assignedToId,
        String decision,
        QuApprovalRoutingAction.Response routing
    ) {
        applyReviewDecision(relatedRecordId, assignedToId, decision, routing);
    }

    private static void applyReviewDecision(
        Id relatedRecordId,
        Id assignedToId,
        String decision,
        QuApprovalRoutingAction.Response routing
    ) {
        if (relatedRecordId == null || relatedRecordId.getSObjectType() != Quote.SObjectType) {
            return;
        }
        if (decision == 'Rejected') {
            update new Quote(
                Id = relatedRecordId,
                Status = 'Rejected',
                Approval_Status__c = 'Rejected',
                Approval_Assigned_To__c = null,
                Current_Approval_Sequence__c = null
            );
            QuoteApprovalWorkItemNotificationHandler.notifyQuoteOwnerRejected(relatedRecordId);
        } else {
            advanceQuoteApproval(relatedRecordId, assignedToId, routing);
        }
    }

    public static void syncReviewedWorkItems(List<ApprovalWorkItem> newWorkItems, Map<Id, ApprovalWorkItem> oldWorkItemsById) {
        if (suppressWorkItemStatusSync || newWorkItems == null) {
            return;
        }

        for (ApprovalWorkItem workItem : newWorkItems) {
            if (
                workItem == null ||
                workItem.RelatedRecordId == null ||
                workItem.RelatedRecordId.getSObjectType() != Quote.SObjectType ||
                String.isBlank(workItem.Status)
            ) {
                continue;
            }

            ApprovalWorkItem oldWorkItem = oldWorkItemsById == null ? null : oldWorkItemsById.get(workItem.Id);
            if (oldWorkItem != null && oldWorkItem.Status == workItem.Status) {
                continue;
            }

            if (workItem.Status == 'Approved' || workItem.Status == 'Rejected') {
                applyReviewDecision(workItem.RelatedRecordId, workItem.AssignedToId, workItem.Status, null);
            } else if (workItem.Status == 'Recalled') {
                clearRecalledQuoteApproval(workItem.RelatedRecordId);
            }
        }
    }

    private static void clearRecalledQuoteApproval(Id quoteId) {
        update new Quote(
            Id = quoteId,
            Status = 'Draft',
            Approval_Status__c = null,
            Approval_Assigned_To__c = null,
            Current_Approval_Sequence__c = null,
            Current_Approver__c = null
        );
    }

    @TestVisible
    private static void advanceQuoteApproval(Id quoteId, Id approvedById) {
        advanceQuoteApproval(quoteId, approvedById, null);
    }

    @TestVisible
    private static void advanceQuoteApprovalForTest(
        Id quoteId,
        Id approvedById,
        QuApprovalRoutingAction.Response routing
    ) {
        advanceQuoteApproval(quoteId, approvedById, routing);
    }

    private static void advanceQuoteApproval(
        Id quoteId,
        Id approvedById,
        QuApprovalRoutingAction.Response testRouting
    ) {
        Quote quoteRecord = [
            SELECT Id, Current_Approval_Sequence__c
            FROM Quote
            WHERE Id = :quoteId
            LIMIT 1
        ];

        QuApprovalRoutingAction.Response routing = testRouting == null ? evaluateRouting(quoteId) : testRouting;
        List<QuApprovalRoutingAction.ApprovalStep> steps = parseSteps(routing.stepsJson);
        Integer currentSequence = quoteRecord.Current_Approval_Sequence__c == null
            ? inferCurrentSequence(steps, approvedById)
            : Integer.valueOf(quoteRecord.Current_Approval_Sequence__c);
        QuApprovalRoutingAction.ApprovalStep nextStep = getNextStep(steps, currentSequence);

        if (nextStep == null) {
            update new Quote(
                Id = quoteId,
                Status = 'Approved',
                Approval_Status__c = 'Approved',
                Approval_Assigned_To__c = null,
                Current_Approval_Sequence__c = null
            );
            QuoteApprovalFinalApprovalEmailHandler.notifyQuoteOwnerApproved(quoteId);
            return;
        }

        String nextApproverUsername = getUsername(nextStep.approverId);
        if (String.isBlank(nextApproverUsername)) {
            throw new AuraHandledException('No Active users found in Opportunity Team please contact system Admin');
        }

        update new Quote(
            Id = quoteId,
            Status = 'In Review',
            Approval_Status__c = 'Pending Approval',
            Approval_Assigned_To__c = nextStep.approverId,
            Current_Approval_Sequence__c = nextStep.sequence,
            Approval_Reasons__c = routing.approvalSummary
        );

        String approvalError = submitNextApproval(quoteId, nextStep.persona, nextStep.reasons, nextApproverUsername);
        if (!String.isBlank(approvalError)) {
            throw new AuraHandledException('Next approval submission failed: ' + approvalError);
        }

        QuoteApprovalWorkItemNotificationHandler.notifyAssignedApprover(nextStep.approverId, quoteId);
    }

    @TestVisible
    private static String submitNextApproval(
        Id quoteId,
        String persona,
        String reasons,
        String nextApproverUsername
    ) {
        if (Test.isRunningTest()) {
            return null;
        }

        Invocable.Action approvalAction = Invocable.Action.createCustomAction(
            'flow',
            'standard_approvals__ProcSimpleAppvl'
        );
        approvalAction.setInvocationParameter('recordId', String.valueOf(quoteId));
        approvalAction.setInvocationParameter('submitter', UserInfo.getUserId());
        approvalAction.setInvocationParameter('submissionComments', '');
        approvalAction.setInvocationParameter('submissionInformation', persona + ' - ' + reasons);
        approvalAction.setInvocationParameter('firstApprover', nextApproverUsername);

        List<Invocable.Action.Result> results = approvalAction.invoke();
        if (results.isEmpty() || !results[0].isSuccess()) {
            String message = 'Salesforce did not create the next approval step.';
            if (!results.isEmpty() && !results[0].getErrors().isEmpty()) {
                message = results[0].getErrors()[0].getMessage();
            }
            return message;
        }
        return null;
    }

    @TestVisible
    private static QuApprovalRoutingAction.Response evaluateRouting(Id quoteId) {
        QuApprovalRoutingAction.Request request = new QuApprovalRoutingAction.Request();
        request.quoteId = quoteId;
        return QuApprovalRoutingAction.evaluate(new List<QuApprovalRoutingAction.Request>{ request })[0];
    }

    @TestVisible
    private static List<QuApprovalRoutingAction.ApprovalStep> parseSteps(String stepsJson) {
        if (String.isBlank(stepsJson)) {
            return new List<QuApprovalRoutingAction.ApprovalStep>();
        }
        return (List<QuApprovalRoutingAction.ApprovalStep>) JSON.deserialize(
            stepsJson,
            List<QuApprovalRoutingAction.ApprovalStep>.class
        );
    }

    @TestVisible
    private static Integer inferCurrentSequence(List<QuApprovalRoutingAction.ApprovalStep> steps, Id approvedById) {
        for (QuApprovalRoutingAction.ApprovalStep step : steps) {
            if (step.approverId == approvedById) {
                return step.sequence;
            }
        }
        return steps.isEmpty() ? null : steps[0].sequence;
    }

    @TestVisible
    private static QuApprovalRoutingAction.ApprovalStep getNextStep(
        List<QuApprovalRoutingAction.ApprovalStep> steps,
        Integer currentSequence
    ) {
        if (currentSequence == null) {
            return steps.isEmpty() ? null : steps[0];
        }
        for (QuApprovalRoutingAction.ApprovalStep step : steps) {
            if (step.sequence > currentSequence) {
                return step;
            }
        }
        return null;
    }

    @TestVisible
    private static String getUsername(Id userId) {
        if (userId == null) {
            return null;
        }
        List<User> users = [
            SELECT Username
            FROM User
            WHERE Id = :userId
            LIMIT 1
        ];
        return users.isEmpty() ? null : users[0].Username;
    }

    @TestVisible
    private static Boolean isCurrentUserSystemAdmin() {
        User currentUser = [
            SELECT Profile.Name
            FROM User
            WHERE Id = :UserInfo.getUserId()
            LIMIT 1
        ];
        return currentUser.Profile != null && currentUser.Profile.Name == 'System Administrator';
    }

    @TestVisible
    private static Boolean canCurrentUserReviewAssignedWorkItem(Id assignedToId, Boolean canReviewAllPendingItems) {
        if (canReviewAllPendingItems || assignedToId == UserInfo.getUserId()) {
            return true;
        }
        return getCurrentUserDelegatedAssignedToIds(new Set<Id>{ assignedToId }).contains(assignedToId);
    }

    @TestVisible
    private static Set<Id> getCurrentUserDelegatedAssignedToIds(Set<Id> assignedToIds) {
        Set<Id> delegatedAssignedToIds = new Set<Id>();
        if (assignedToIds == null || assignedToIds.isEmpty()) {
            return delegatedAssignedToIds;
        }

        Set<Id> userIds = new Set<Id>();
        for (Id assignedToId : assignedToIds) {
            if (assignedToId != null && assignedToId.getSObjectType() == User.SObjectType) {
                userIds.add(assignedToId);
            }
        }
        if (userIds.isEmpty()) {
            return delegatedAssignedToIds;
        }

        for (User assignedUser : [
            SELECT Id
            FROM User
            WHERE Id IN :userIds
            AND DelegatedApproverId = :UserInfo.getUserId()
        ]) {
            delegatedAssignedToIds.add(assignedUser.Id);
        }
        return delegatedAssignedToIds;
    }

    private static Id resolveQuoteId(Id recordId) {
        Schema.SObjectType recordType = recordId.getSObjectType();
        if (recordType == Quote.SObjectType) {
            return recordId;
        }

        if (recordType == ApprovalWorkItem.SObjectType) {
            List<ApprovalWorkItem> workItems = [
                SELECT RelatedRecordId
                FROM ApprovalWorkItem
                WHERE Id = :recordId
                LIMIT 1
            ];
            if (
                !workItems.isEmpty()
                && workItems[0].RelatedRecordId != null
                && workItems[0].RelatedRecordId.getSObjectType() == Quote.SObjectType
            ) {
                return workItems[0].RelatedRecordId;
            }
        }

        if (recordType == ApprovalSubmission.SObjectType) {
            List<ApprovalSubmission> submissions = [
                SELECT RelatedRecordId
                FROM ApprovalSubmission
                WHERE Id = :recordId
                LIMIT 1
            ];
            if (
                !submissions.isEmpty()
                && submissions[0].RelatedRecordId != null
                && submissions[0].RelatedRecordId.getSObjectType() == Quote.SObjectType
            ) {
                return submissions[0].RelatedRecordId;
            }
        }

        return null;
    }

    private static void applyRelatedRecord(ApprovalHistoryRow row, Quote quoteRecord) {
        row.relatedRecordId = quoteRecord.Id;
        row.relatedRecordName = quoteRecord.Name;
        row.relatedRecordObject = 'Quote';
    }

    @TestVisible
    private static ApprovalHistoryRow buildWorkItemRow(
        Quote quoteRecord,
        ApprovalWorkItem workItem,
        ApprovalSubmission submission,
        ApprovalWorkItem stageSourceWorkItem,
        Map<Id, String> opportunityTeamRoleByUserId,
        Map<Id, String> userRoleByUserId,
        Boolean canReviewAllPendingItems
    ) {
        return buildWorkItemRow(
            quoteRecord,
            workItem,
            submission,
            stageSourceWorkItem,
            opportunityTeamRoleByUserId,
            userRoleByUserId,
            canReviewAllPendingItems,
            new Set<Id>()
        );
    }

    private static ApprovalHistoryRow buildWorkItemRow(
        Quote quoteRecord,
        ApprovalWorkItem workItem,
        ApprovalSubmission submission,
        ApprovalWorkItem stageSourceWorkItem,
        Map<Id, String> opportunityTeamRoleByUserId,
        Map<Id, String> userRoleByUserId,
        Boolean canReviewAllPendingItems,
        Set<Id> delegatedAssignedToIds
    ) {
        ApprovalHistoryRow row = new ApprovalHistoryRow();
        applyRelatedRecord(row, quoteRecord);
        row.approvalSubmissionId = workItem.ApprovalSubmissionId;
        row.approvalSubmissionName = submission == null
            ? (workItem.ApprovalSubmission == null ? null : workItem.ApprovalSubmission.Name)
            : submission.Name;
        row.submissionStatus = submission == null
            ? (workItem.ApprovalSubmission == null ? null : workItem.ApprovalSubmission.Status)
            : submission.Status;
        row.submissionComments = submission == null ? null : submission.Comments;
        row.submissionCreatedDate = submission == null
            ? (workItem.ApprovalSubmission == null ? null : workItem.ApprovalSubmission.CreatedDate)
            : submission.CreatedDate;

        row.approvalWorkItemId = workItem.Id;
        row.approvalWorkItemName = workItem.Name;
        row.approvalStageName = resolveApprovalStageName(
            stageSourceWorkItem,
            opportunityTeamRoleByUserId,
            userRoleByUserId
        );
        row.workItemStatus = workItem.Status;
        row.workItemComments = workItem.Comments;
        row.displayComments = String.isBlank(workItem.Comments) ? row.submissionComments : workItem.Comments;
        row.workItemCreatedDate = workItem.CreatedDate;
        row.reviewedById = workItem.ReviewedById;
        row.reviewedByName = workItem.ReviewedBy == null ? null : workItem.ReviewedBy.Name;
        row.reviewedDate = workItem.ReviewedDate;
        row.assignedToId = workItem.AssignedToId;
        row.assignedToName = workItem.AssignedTo == null ? null : workItem.AssignedTo.Name;
        row.assignedToUsername = workItem.AssignedTo == null ? null : workItem.AssignedTo.Username;
        row.canReview = workItem.Status == 'Assigned'
            && (
                workItem.AssignedToId == UserInfo.getUserId() ||
                canReviewAllPendingItems ||
                delegatedAssignedToIds.contains(workItem.AssignedToId)
            );
        return row;
    }

    @TestVisible
    private static ApprovalHistoryRow buildSubmissionOnlyRow(Quote quoteRecord, ApprovalSubmission submission) {
        ApprovalHistoryRow row = new ApprovalHistoryRow();
        applyRelatedRecord(row, quoteRecord);
        row.approvalSubmissionId = submission.Id;
        row.approvalSubmissionName = submission.Name;
        row.submissionStatus = submission.Status;
        row.submissionComments = submission.Comments;
        row.displayComments = submission.Comments;
        row.submissionCreatedDate = submission.CreatedDate;
        return row;
    }

    @TestVisible
    private static Map<Id, String> getOpportunityTeamRoles(Id opportunityId, Set<Id> assignedToIds) {
        if (opportunityId == null) {
            return getOpportunityTeamRolesForOpportunities(new Set<Id>(), assignedToIds);
        }
        return getOpportunityTeamRolesForOpportunities(new Set<Id>{ opportunityId }, assignedToIds);
    }

    private static Set<Id> collectOpportunityIds(List<Quote> quoteRecords) {
        Set<Id> opportunityIds = new Set<Id>();
        for (Quote quoteRecord : quoteRecords) {
            if (quoteRecord.OpportunityId != null) {
                opportunityIds.add(quoteRecord.OpportunityId);
            }
        }
        return opportunityIds;
    }

    private static Map<Id, String> getOpportunityTeamRolesForOpportunities(Set<Id> opportunityIds, Set<Id> assignedToIds) {
        Map<Id, String> roleByUserId = new Map<Id, String>();
        if (
            opportunityIds.isEmpty() ||
            assignedToIds.isEmpty() ||
            !Schema.getGlobalDescribe().containsKey('OpportunityTeamMember')
        ) {
            return roleByUserId;
        }

        for (SObject teamMember : Database.query(
            'SELECT UserId, TeamMemberRole ' +
            'FROM OpportunityTeamMember ' +
            'WHERE OpportunityId IN :opportunityIds ' +
            'AND UserId IN :assignedToIds'
        )) {
            String teamMemberRole = (String) teamMember.get('TeamMemberRole');
            if (!String.isBlank(teamMemberRole)) {
                roleByUserId.put((Id) teamMember.get('UserId'), teamMemberRole);
            }
        }
        return roleByUserId;
    }

    @TestVisible
    private static Map<Id, String> getUserRoles(Set<Id> assignedToIds) {
        Map<Id, String> roleByUserId = new Map<Id, String>();
        if (assignedToIds.isEmpty()) {
            return roleByUserId;
        }

        for (User approver : [
            SELECT Id, UserRole.Name
            FROM User
            WHERE Id IN :assignedToIds
        ]) {
            if (approver.UserRole != null && !String.isBlank(approver.UserRole.Name)) {
                roleByUserId.put(approver.Id, approver.UserRole.Name);
            }
        }
        return roleByUserId;
    }

    @TestVisible
    private static String resolveApprovalStageName(
        ApprovalWorkItem workItem,
        Map<Id, String> opportunityTeamRoleByUserId,
        Map<Id, String> userRoleByUserId
    ) {
        String opportunityTeamRole = opportunityTeamRoleByUserId.get(workItem.AssignedToId);
        if (!String.isBlank(opportunityTeamRole)) {
            return opportunityTeamRole;
        }

        String userRole = userRoleByUserId.get(workItem.AssignedToId);
        if (!String.isBlank(userRole)) {
            return userRole;
        }

        return workItem.ApprovalConditionName;
    }

    private class ApprovalHistorySorter implements Comparator<ApprovalHistoryRow> {
        public Integer compare(ApprovalHistoryRow leftRow, ApprovalHistoryRow rightRow) {
            if (leftRow.submissionCreatedDate == rightRow.submissionCreatedDate) {
                return 0;
            }
            if (leftRow.submissionCreatedDate == null) {
                return 1;
            }
            if (rightRow.submissionCreatedDate == null) {
                return -1;
            }
            return leftRow.submissionCreatedDate > rightRow.submissionCreatedDate ? -1 : 1;
        }
    }
}