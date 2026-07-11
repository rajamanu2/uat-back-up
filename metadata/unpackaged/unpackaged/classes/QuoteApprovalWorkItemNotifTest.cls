@IsTest
private class QuoteApprovalWorkItemNotifTest {
    @IsTest
    static void sendsApproverEmailWhenNotificationTypeIsMissing() {
        Quote quoteRecord = createQuote();
        QuoteApprovalWorkItemNotificationHandler.notificationTypeIdForTest = null;
        QuoteApprovalWorkItemNotificationHandler.skipNotificationTypeForTest = true;
        QuoteApprovalWorkItemNotificationHandler.sentNotificationCountForTest = 0;
        QuoteApprovalWorkItemNotificationHandler.sentEmailCountForTest = 0;
        QuoteApprovalWorkItemNotificationHandler.failedEmailCountForTest = 0;
        QuoteApprovalWorkItemNotificationHandler.emailSubjectForTest = null;
        QuoteApprovalWorkItemNotificationHandler.emailBodyForTest = null;
        QuoteApprovalWorkItemNotificationHandler.emailHtmlBodyForTest = null;
        QuoteApprovalWorkItemNotificationHandler.emailTemplateSubjectForTest = 'Quote approval assigned: {!Quote.QuoteNumber}';
        QuoteApprovalWorkItemNotificationHandler.emailTemplateBodyForTest =
            'Hello {!User.Name}' + '\n' +
            'Quote# {!Quote.QuoteNumber} {!ApprovalLink}';

        Test.startTest();
        QuoteApprovalWorkItemNotificationHandler.notifyAssignedApprover(UserInfo.getUserId(), quoteRecord.Id);
        Test.stopTest();

        System.assertEquals(
            0,
            QuoteApprovalWorkItemNotificationHandler.sentNotificationCountForTest,
            'Missing custom notification metadata should only skip the bell notification.'
        );
        System.assertEquals(
            1,
            QuoteApprovalWorkItemNotificationHandler.sentEmailCountForTest,
            'Approver email should still be sent when the bell notification type is missing.'
        );
        System.assertEquals(
            0,
            QuoteApprovalWorkItemNotificationHandler.failedEmailCountForTest,
            'Email send should not be counted as failed.'
        );
        System.assert(
            QuoteApprovalWorkItemNotificationHandler.emailBodyForTest.contains(quoteRecord.QuoteNumber),
            'Email body should still merge quote details.'
        );
        QuoteApprovalWorkItemNotificationHandler.skipNotificationTypeForTest = false;
    }

    @IsTest
    static void notifiesAssignedUserForQuoteWorkItem() {
        Quote quoteRecord = createQuote();
        QuoteApprovalWorkItemNotificationHandler.notificationTypeIdForTest = UserInfo.getUserId();
        QuoteApprovalWorkItemNotificationHandler.sentNotificationCountForTest = 0;
        QuoteApprovalWorkItemNotificationHandler.sentEmailCountForTest = 0;
        QuoteApprovalWorkItemNotificationHandler.failedEmailCountForTest = 0;
        QuoteApprovalWorkItemNotificationHandler.targetPageRefForTest = null;
        QuoteApprovalWorkItemNotificationHandler.notificationTitleForTest = null;
        QuoteApprovalWorkItemNotificationHandler.notificationBodyForTest = null;
        QuoteApprovalWorkItemNotificationHandler.emailSubjectForTest = null;
        QuoteApprovalWorkItemNotificationHandler.emailBodyForTest = null;
        QuoteApprovalWorkItemNotificationHandler.emailHtmlBodyForTest = null;
        QuoteApprovalWorkItemNotificationHandler.orgWideEmailAddressIdForTest = null;
        QuoteApprovalWorkItemNotificationHandler.emailTemplateSubjectForTest = 'Quote approval assigned: {!Quote.QuoteNumber}';
        QuoteApprovalWorkItemNotificationHandler.emailTemplateBodyForTest =
            'Hello {!User.Name}' + '\n\n' +
            'Quote# {!Quote.QuoteNumber} has been submitted to you for your approval. Please click here to Approve/Reject - {!ApprovalLink}' + '\n\n' +
            'Opportunity Name: {!Opportunity.Name}' + '\n' +
            'Opportunity Number: {!Opportunity.Rogers_Opp_ID__c}' + '\n\n' +
            'Thanks,' + '\n' +
            'QuData Centres';

        Test.startTest();
        QuoteApprovalWorkItemNotificationHandler.notifyAssignedApprover(UserInfo.getUserId(), quoteRecord.Id);
        Test.stopTest();

        System.assertEquals(
            1,
            QuoteApprovalWorkItemNotificationHandler.sentNotificationCountForTest,
            'A quote approval work item should send one custom notification to the assigned user.'
        );
        System.assert(
            QuoteApprovalWorkItemNotificationHandler.targetPageRefForTest.contains(String.valueOf(quoteRecord.Id)),
            'The custom notification should navigate to the quote record.'
        );
        System.assert(
            QuoteApprovalWorkItemNotificationHandler.targetPageRefForTest.contains('standard__component'),
            'The custom notification should use an explicit Lightning component page reference.'
        );
        System.assert(
            QuoteApprovalWorkItemNotificationHandler.targetPageRefForTest.contains('c__quoteApprovalHistory'),
            'The custom notification should navigate directly to the approval history component.'
        );
        System.assertEquals('Quote approval assigned', QuoteApprovalWorkItemNotificationHandler.notificationTitleForTest);
        System.assertEquals(
            1,
            QuoteApprovalWorkItemNotificationHandler.sentEmailCountForTest,
            'A quote approval work item should send one email to the assigned user.'
        );
        System.assertEquals(
            0,
            QuoteApprovalWorkItemNotificationHandler.failedEmailCountForTest,
            'A successful email notification should not be counted as a failure.'
        );
        System.assert(
            QuoteApprovalWorkItemNotificationHandler.emailSubjectForTest.contains(quoteRecord.QuoteNumber),
            'The email subject should identify the quote number.'
        );
        System.assert(
            QuoteApprovalWorkItemNotificationHandler.emailBodyForTest.contains('Hello ' + UserInfo.getName()),
            'The email body should identify the assigned approver.'
        );
        System.assert(
            QuoteApprovalWorkItemNotificationHandler.emailBodyForTest.contains('Quote# ' + quoteRecord.QuoteNumber),
            'The email should include the quote number.'
        );
        System.assert(
            QuoteApprovalWorkItemNotificationHandler.emailBodyForTest.contains('Opportunity Name: ' + quoteRecord.Opportunity.Name),
            'The email should include the opportunity name.'
        );
        System.assert(
            QuoteApprovalWorkItemNotificationHandler.emailBodyForTest.contains(
                'Opportunity Number: ' + quoteRecord.Opportunity.Rogers_Opp_ID__c
            ),
            'The email should include the opportunity number.'
        );
        System.assert(
            QuoteApprovalWorkItemNotificationHandler.emailBodyForTest.contains('/lightning/cmp/c__quoteApprovalHistory?c__recordId=' + String.valueOf(quoteRecord.Id)),
            'The email should open the approval history component directly.'
        );
        System.assert(
            QuoteApprovalWorkItemNotificationHandler.emailHtmlBodyForTest.contains('>record</a>'),
            'The HTML email should show a short clickable record link instead of the full URL.'
        );
        System.assert(
            QuoteApprovalWorkItemNotificationHandler.emailHtmlBodyForTest.contains('/lightning/cmp/c__quoteApprovalHistory?c__recordId=' + String.valueOf(quoteRecord.Id)),
            'The short record link should still point to the approval history component.'
        );
    }

    @IsTest
    static void notifiesQuoteOwnerWhenQuoteIsRejected() {
        Quote quoteRecord = createQuote();
        QuoteApprovalWorkItemNotificationHandler.notificationTypeIdForTest = UserInfo.getUserId();
        QuoteApprovalWorkItemNotificationHandler.sentNotificationCountForTest = 0;
        QuoteApprovalWorkItemNotificationHandler.failedNotificationCountForTest = 0;
        QuoteApprovalWorkItemNotificationHandler.sentEmailCountForTest = 0;
        QuoteApprovalWorkItemNotificationHandler.targetPageRefForTest = null;
        QuoteApprovalWorkItemNotificationHandler.notificationTitleForTest = null;
        QuoteApprovalWorkItemNotificationHandler.notificationBodyForTest = null;

        Test.startTest();
        QuoteApprovalWorkItemNotificationHandler.notifyQuoteOwnerRejected(quoteRecord.Id);
        Test.stopTest();

        System.assertEquals(
            1,
            QuoteApprovalWorkItemNotificationHandler.sentNotificationCountForTest,
            'A rejected quote should send one bell notification to the quote owner.'
        );
        System.assertEquals(
            0,
            QuoteApprovalWorkItemNotificationHandler.failedNotificationCountForTest,
            'The rejected quote notification should not fail.'
        );
        System.assertEquals(
            0,
            QuoteApprovalWorkItemNotificationHandler.sentEmailCountForTest,
            'Rejection bell notification should not send an email.'
        );
        System.assertEquals('Quote rejected', QuoteApprovalWorkItemNotificationHandler.notificationTitleForTest);
        System.assertEquals(
            quoteRecord.QuoteNumber + ' - This quote has been rejected',
            QuoteApprovalWorkItemNotificationHandler.notificationBodyForTest,
            'The bell notification should show the requested rejected message.'
        );
        System.assert(
            QuoteApprovalWorkItemNotificationHandler.targetPageRefForTest.contains(String.valueOf(quoteRecord.Id)),
            'The notification should navigate to the rejected quote approval record.'
        );
        System.assert(
            QuoteApprovalWorkItemNotificationHandler.targetPageRefForTest.contains('c__quoteApprovalHistory'),
            'The notification should open the approval history component.'
        );
    }

    @IsTest
    static void ignoresIncompleteWorkItems() {
        QuoteApprovalWorkItemNotificationHandler.notificationTypeIdForTest = UserInfo.getUserId();
        QuoteApprovalWorkItemNotificationHandler.sentNotificationCountForTest = 0;
        QuoteApprovalWorkItemNotificationHandler.sentEmailCountForTest = 0;
        QuoteApprovalWorkItemNotificationHandler.failedEmailCountForTest = 0;
        QuoteApprovalWorkItemNotificationHandler.targetPageRefForTest = null;
        QuoteApprovalWorkItemNotificationHandler.notificationTitleForTest = null;
        QuoteApprovalWorkItemNotificationHandler.notificationBodyForTest = null;
        QuoteApprovalWorkItemNotificationHandler.emailSubjectForTest = null;
        QuoteApprovalWorkItemNotificationHandler.emailBodyForTest = null;
        QuoteApprovalWorkItemNotificationHandler.emailHtmlBodyForTest = null;
        QuoteApprovalWorkItemNotificationHandler.orgWideEmailAddressIdForTest = null;
        QuoteApprovalWorkItemNotificationHandler.emailTemplateSubjectForTest = 'Quote approval assigned: {!Quote.QuoteNumber}';
        QuoteApprovalWorkItemNotificationHandler.emailTemplateBodyForTest =
            'Hello {!User.Name}' + '\n\n' +
            'Quote# {!Quote.QuoteNumber} has been submitted to you for your approval. Please click here to Approve/Reject - {!ApprovalLink}' + '\n\n' +
            'Opportunity Name: {!Opportunity.Name}' + '\n' +
            'Opportunity Number: {!Opportunity.Rogers_Opp_ID__c}' + '\n\n' +
            'Thanks,' + '\n' +
            'QuData Centres';

        Test.startTest();
        QuoteApprovalWorkItemNotificationHandler.notifyAssignedApprover(UserInfo.getUserId(), null);
        QuoteApprovalWorkItemNotificationHandler.notifyAssignedApprover(null, UserInfo.getUserId());
        QuoteApprovalWorkItemNotificationHandler.notifyQuoteOwnerRejected(null);
        Test.stopTest();

        System.assertEquals(0, QuoteApprovalWorkItemNotificationHandler.sentNotificationCountForTest);
        System.assertEquals(0, QuoteApprovalWorkItemNotificationHandler.sentEmailCountForTest);
        System.assertEquals(0, QuoteApprovalWorkItemNotificationHandler.failedEmailCountForTest);
        System.assertEquals(null, QuoteApprovalWorkItemNotificationHandler.targetPageRefForTest);
        System.assertEquals(null, QuoteApprovalWorkItemNotificationHandler.notificationTitleForTest);
        System.assertEquals(null, QuoteApprovalWorkItemNotificationHandler.notificationBodyForTest);
        System.assertEquals(null, QuoteApprovalWorkItemNotificationHandler.emailSubjectForTest);
        System.assertEquals(null, QuoteApprovalWorkItemNotificationHandler.emailBodyForTest);
        System.assertEquals(null, QuoteApprovalWorkItemNotificationHandler.emailHtmlBodyForTest);
    }

    private static Quote createQuote() {
        String suffix = uniqueSuffix();
        Account account = new Account(
            Name = 'Notification Account ' + suffix,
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
        Database.insert(account, duplicateRuleOptions());

        Contact contact = new Contact(
            FirstName = 'Notification',
            LastName = 'Contact ' + suffix,
            AccountId = account.Id,
            Email = 'notification.contact.' + suffix + '@example.com',
            Phone = '555-0101',
            Role__c = 'Signatory',
            Title = 'Approver'
        );
        insert contact;

        Opportunity opportunity = new Opportunity(
            Name = 'Notification Opportunity',
            AccountId = account.Id,
            Primary_Contact__c = contact.Id,
            Rogers_Opp_ID__c = 'ROGERS-NOTIFICATION',
            StageName = 'Identify',
            CloseDate = Date.today().addDays(30)
        );
        insert opportunity;

        Quote quoteRecord = new Quote(
            Name = 'Notification Quote',
            OpportunityId = opportunity.Id,
            ContactId = contact.Id,
            Pricebook2Id = Test.getStandardPricebookId(),
            Status = 'Draft'
        );
        insert quoteRecord;
        return [
            SELECT Id, Name, QuoteNumber, Opportunity.Name, Opportunity.Rogers_Opp_ID__c
            FROM Quote
            WHERE Id = :quoteRecord.Id
            LIMIT 1
        ];
    }

    private static String uniqueSuffix() {
        return String.valueOf(Math.abs(Crypto.getRandomInteger()));
    }

    private static Database.DMLOptions duplicateRuleOptions() {
        Database.DMLOptions options = new Database.DMLOptions();
        options.DuplicateRuleHeader.allowSave = true;
        return options;
    }
}