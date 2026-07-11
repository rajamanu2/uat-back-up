@IsTest
private class QuoteApprovalOppOwnerEmailCoverage {
    @IsTest
    static void sendsStatusUpdateToOpportunityOwner() {
        User opportunityOwner = createUser('oppowner');
        Id quoteOwnerId = UserInfo.getUserId();
        Quote quoteRecord = createQuote(opportunityOwner.Id, quoteOwnerId);
        resetHandlerState();
        QuoteApprovalOppOwnerEmailHandler.emailTemplateSubjectForTest =
            'Quote {!Quote.QuoteNumber} status: {!Quote.Status}';
        QuoteApprovalOppOwnerEmailHandler.emailTemplateBodyForTest =
            'Hello {!User.Name}' + '\n\n' +
            'Quote# {!Quote.QuoteNumber} status changed to {!Quote.Status}. {!QuoteLink}' + '\n' +
            'Opportunity Name: {!Opportunity.Name}' + '\n' +
            'Opportunity Number: {!Opportunity.Rogers_Opp_ID__c}';

        Test.startTest();
        QuoteApprovalOppOwnerEmailHandler.notifyStatusUpdates(
            new List<Quote>{ new Quote(Id = quoteRecord.Id, Status = 'Needs Review') },
            new Map<Id, Quote>{ quoteRecord.Id => new Quote(Id = quoteRecord.Id, Status = 'Draft') }
        );
        Test.stopTest();

        System.assertEquals(
            2,
            QuoteApprovalOppOwnerEmailHandler.sentEmailCountForTest,
            'A status change into the approval path should email the opportunity owner and account owner.'
        );
        System.assertEquals(
            0,
            QuoteApprovalOppOwnerEmailHandler.failedEmailCountForTest,
            'A successful status email should not be counted as a failure.'
        );
        System.assert(
            QuoteApprovalOppOwnerEmailHandler.recipientIdsForTest.contains(opportunityOwner.Id),
            'Status emails should go to the Opportunity Owner.'
        );
        System.assert(
            QuoteApprovalOppOwnerEmailHandler.recipientIdsForTest.contains(quoteOwnerId),
            'Status emails should also go to the Account Owner.'
        );
        System.assert(
            QuoteApprovalOppOwnerEmailHandler.emailBodyForTest.contains('Needs Review'),
            'The status email should identify the new quote status.'
        );
        System.assert(
            QuoteApprovalOppOwnerEmailHandler.emailBodyForTest.contains('Opportunity Name: ' + quoteRecord.Opportunity.Name),
            'The status email should include the opportunity name.'
        );
        System.assert(
            QuoteApprovalOppOwnerEmailHandler.emailBodyForTest.contains(
                'Opportunity Number: ' + quoteRecord.Opportunity.Rogers_Opp_ID__c
            ),
            'The status email should include the opportunity number.'
        );
        System.assert(
            QuoteApprovalOppOwnerEmailHandler.emailHtmlBodyForTest.contains('>record</a>'),
            'The HTML status email should show a short record link.'
        );
    }

    @IsTest
    static void ignoresUnchangedOrFinalApprovedStatus() {
        User opportunityOwner = createUser('noemail');
        Id quoteOwnerId = UserInfo.getUserId();
        Quote quoteRecord = createQuote(opportunityOwner.Id, quoteOwnerId);
        resetHandlerState();
        QuoteApprovalOppOwnerEmailHandler.emailTemplateSubjectForTest = 'Quote {!Quote.QuoteNumber}';
        QuoteApprovalOppOwnerEmailHandler.emailTemplateBodyForTest = 'Quote {!Quote.QuoteNumber} {!Quote.Status}';

        Test.startTest();
        QuoteApprovalOppOwnerEmailHandler.notifyStatusUpdates(
            new List<Quote>{ new Quote(Id = quoteRecord.Id, Status = 'Draft') },
            new Map<Id, Quote>{ quoteRecord.Id => new Quote(Id = quoteRecord.Id, Status = 'Draft') }
        );
        QuoteApprovalOppOwnerEmailHandler.notifyStatusUpdates(
            new List<Quote>{ new Quote(Id = quoteRecord.Id, Status = 'Approved') },
            new Map<Id, Quote>{ quoteRecord.Id => new Quote(Id = quoteRecord.Id, Status = 'In Review') }
        );
        Test.stopTest();

        System.assertEquals(
            0,
            QuoteApprovalOppOwnerEmailHandler.sentEmailCountForTest,
            'Unchanged statuses and final approval should not use the status update email path.'
        );
    }

    @IsTest
    static void sendsRejectedStatusUpdateOnceWhenAlreadyNotifiedInTransaction() {
        User opportunityOwner = createUser('rejowner');
        Id quoteOwnerId = UserInfo.getUserId();
        Quote quoteRecord = createQuote(opportunityOwner.Id, quoteOwnerId);
        update new Quote(Id = quoteRecord.Id, Status = 'Rejected');

        resetHandlerState();
        QuoteApprovalOppOwnerEmailHandler.emailTemplateSubjectForTest = 'Quote {!Quote.QuoteNumber} status: {!Quote.Status}';
        QuoteApprovalOppOwnerEmailHandler.emailTemplateBodyForTest = 'Quote {!Quote.QuoteNumber} {!Quote.Status} {!QuoteLink}';

        Test.startTest();
        QuoteApprovalOppOwnerEmailHandler.notifyCurrentStatus(quoteRecord.Id);
        QuoteApprovalOppOwnerEmailHandler.notifyCurrentStatus(quoteRecord.Id);
        Test.stopTest();

        System.assertEquals(
            2,
            QuoteApprovalOppOwnerEmailHandler.sentEmailCountForTest,
            'Rejected status should email the opportunity owner and account owner only once each.'
        );
        System.assert(
            QuoteApprovalOppOwnerEmailHandler.recipientIdsForTest.contains(opportunityOwner.Id),
            'Rejected status emails should go to the Opportunity Owner.'
        );
        System.assert(
            QuoteApprovalOppOwnerEmailHandler.recipientIdsForTest.contains(quoteOwnerId),
            'Rejected status emails should also go to the Account Owner.'
        );
        System.assert(
            QuoteApprovalOppOwnerEmailHandler.emailBodyForTest.contains('Rejected'),
            'The rejected email should show the Rejected status.'
        );
    }

    @IsTest
    static void statusUpdateEmailControllerReturnsQuoteDetails() {
        Quote quoteRecord = createQuote(UserInfo.getUserId(), UserInfo.getUserId());

        QuoteApprovalStatusUpdateEmailController controller = new QuoteApprovalStatusUpdateEmailController();
        controller.quoteId = quoteRecord.Id;

        System.assertEquals(quoteRecord.Quote_Number_Text__c, controller.getQuoteNumber());
        System.assertEquals(quoteRecord.Name, controller.getQuoteName());
        System.assertEquals('Draft', controller.getQuoteStatus());
        System.assertEquals(quoteRecord.Opportunity.Name, controller.getOpportunityName());
        System.assertEquals(quoteRecord.Opportunity.Opportunity_Number__c, controller.getOpportunityNumber());
        controller.getOpportunityOwnerName();
        controller.getQuoteOwnerName();
        controller.getAccountOwnerName();
        System.assertEquals('Central', controller.getRegion());
        System.assert(
            controller.getQuoteUrl().contains('/lightning/r/Quote/' + String.valueOf(quoteRecord.Id) + '/view'),
            'The status update template should link to the quote record.'
        );

        QuoteApprovalStatusUpdateEmailController blankController = new QuoteApprovalStatusUpdateEmailController();
        System.assertEquals('', blankController.getQuoteNumber());
        System.assertEquals('', blankController.getQuoteName());
        System.assertEquals('', blankController.getQuoteStatus());
        System.assertEquals('', blankController.getOpportunityName());
        System.assertEquals('', blankController.getOpportunityNumber());
        System.assertEquals('', blankController.getOpportunityOwnerName());
        System.assertEquals('', blankController.getQuoteOwnerName());
        System.assertEquals('', blankController.getAccountOwnerName());
        System.assertEquals('', blankController.getRegion());
        System.assertEquals(null, blankController.getQuoteUrl());
    }

    private static void resetHandlerState() {
        QuoteApprovalOppOwnerEmailHandler.sentEmailCountForTest = 0;
        QuoteApprovalOppOwnerEmailHandler.failedEmailCountForTest = 0;
        QuoteApprovalOppOwnerEmailHandler.emailSubjectForTest = null;
        QuoteApprovalOppOwnerEmailHandler.emailBodyForTest = null;
        QuoteApprovalOppOwnerEmailHandler.emailHtmlBodyForTest = null;
        QuoteApprovalOppOwnerEmailHandler.orgWideEmailAddressIdForTest = null;
        QuoteApprovalOppOwnerEmailHandler.recipientIdForTest = null;
        QuoteApprovalOppOwnerEmailHandler.recipientIdsForTest.clear();
        QuoteApprovalOppOwnerEmailHandler.emailTemplateSubjectForTest = null;
        QuoteApprovalOppOwnerEmailHandler.emailTemplateBodyForTest = null;
        QuoteApprovalOppOwnerEmailHandler.notifiedStatusKeysForTest.clear();
    }

    private static Quote createQuote(Id opportunityOwnerId, Id quoteOwnerId) {
        String suffix = uniqueSuffix();
        Account account = new Account(
            Name = 'Status Email Account ' + suffix,
            Region__c = 'Central',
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
            FirstName = 'Status',
            LastName = 'Email ' + suffix,
            AccountId = account.Id,
            Email = 'status.email.' + suffix + '@example.com',
            Phone = '555-0103',
            Role__c = 'Signatory',
            Title = 'Approver'
        );
        insert contact;

        Id standardPricebookId = Test.getStandardPricebookId();
        Opportunity opportunity = new Opportunity(
            Name = 'Status Email Opportunity ' + suffix,
            AccountId = account.Id,
            OwnerId = opportunityOwnerId,
            Primary_Contact__c = contact.Id,
            Opportunity_Number__c = '2606-STATUS-EMAIL',
            Rogers_Opp_ID__c = 'ROGERS-STATUS-EMAIL',
            Pricebook2Id = standardPricebookId,
            StageName = 'Identify',
            CloseDate = Date.today().addDays(30)
        );
        insert opportunity;

        Quote quoteRecord = new Quote(
            Name = 'Status Email Quote ' + suffix,
            OpportunityId = opportunity.Id,
            ContactId = contact.Id,
            Pricebook2Id = standardPricebookId,
            OwnerId = quoteOwnerId,
            Status = 'Draft'
        );
        insert quoteRecord;
        return [
            SELECT Id, Name, QuoteNumber, Quote_Number_Text__c,
                Opportunity.Name, Opportunity.Opportunity_Number__c, Opportunity.Rogers_Opp_ID__c,
                Opportunity.Account.Region__c
            FROM Quote
            WHERE Id = :quoteRecord.Id
            LIMIT 1
        ];
    }

    private static User createUser(String aliasPrefix) {
        String suffix = uniqueSuffix();
        Profile profileRecord = [
            SELECT Id
            FROM Profile
            WHERE UserType = 'Standard'
            LIMIT 1
        ];
        User userRecord = new User(
            Alias = aliasPrefix.left(7),
            Email = aliasPrefix + '.' + suffix + '@example.com',
            EmailEncodingKey = 'UTF-8',
            LastName = aliasPrefix + suffix,
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            ProfileId = profileRecord.Id,
            TimeZoneSidKey = 'America/New_York',
            UserName = aliasPrefix + '.' + suffix + '@example.com'
        );
        insert userRecord;
        return [
            SELECT Id, Name
            FROM User
            WHERE Id = :userRecord.Id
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