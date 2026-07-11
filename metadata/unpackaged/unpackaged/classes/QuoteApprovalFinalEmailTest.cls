@IsTest
private class QuoteApprovalFinalEmailTest {
    @IsTest
    static void sendsApprovedConfirmationToOpportunityOwner() {
        User opportunityOwner = createUser('finalown');
        Id quoteOwnerId = UserInfo.getUserId();
        Quote quoteRecord = createQuote(opportunityOwner.Id, quoteOwnerId);
        QuoteApprovalFinalApprovalEmailHandler.sentEmailCountForTest = 0;
        QuoteApprovalFinalApprovalEmailHandler.failedEmailCountForTest = 0;
        QuoteApprovalFinalApprovalEmailHandler.emailSubjectForTest = null;
        QuoteApprovalFinalApprovalEmailHandler.emailBodyForTest = null;
        QuoteApprovalFinalApprovalEmailHandler.emailHtmlBodyForTest = null;
        QuoteApprovalFinalApprovalEmailHandler.orgWideEmailAddressIdForTest = null;
        QuoteApprovalFinalApprovalEmailHandler.recipientIdForTest = null;
        QuoteApprovalFinalApprovalEmailHandler.recipientIdsForTest.clear();
        QuoteApprovalFinalApprovalEmailHandler.emailTemplateSubjectForTest =
            'Quote {!Quote.QuoteNumber} has been approved';
        QuoteApprovalFinalApprovalEmailHandler.emailTemplateBodyForTest =
            'Hello {!User.Name}' + '\n\n' +
            'Quote# {!Quote.QuoteNumber} has been approved. Please click here to view the quote - {!QuoteLink}' + '\n\n' +
            'Opportunity Name: {!Opportunity.Name}' + '\n' +
            'Opportunity Number: {!Opportunity.Rogers_Opp_ID__c}' + '\n\n' +
            'Thanks,' + '\n' +
            'QuData Centres';

        Test.startTest();
        QuoteApprovalFinalApprovalEmailHandler.notifyQuoteOwnerApproved(quoteRecord.Id);
        Test.stopTest();

        System.assertEquals(
            2,
            QuoteApprovalFinalApprovalEmailHandler.sentEmailCountForTest,
            'Final approval should send confirmation emails to the opportunity owner and account owner.'
        );
        System.assert(
            QuoteApprovalFinalApprovalEmailHandler.recipientIdsForTest.contains(opportunityOwner.Id),
            'Final approval emails should go to the Opportunity Owner.'
        );
        System.assert(
            QuoteApprovalFinalApprovalEmailHandler.recipientIdsForTest.contains(quoteOwnerId),
            'Final approval emails should also go to the Account Owner.'
        );
        System.assertEquals(
            0,
            QuoteApprovalFinalApprovalEmailHandler.failedEmailCountForTest,
            'A successful confirmation email should not be counted as a failure.'
        );
        System.assert(
            QuoteApprovalFinalApprovalEmailHandler.emailSubjectForTest.contains(quoteRecord.QuoteNumber),
            'The confirmation email subject should identify the quote number.'
        );
        System.assert(
            QuoteApprovalFinalApprovalEmailHandler.emailBodyForTest.contains('Hello '),
            'The confirmation email should identify the recipient.'
        );
        System.assert(
            QuoteApprovalFinalApprovalEmailHandler.emailBodyForTest.contains('Quote# ' + quoteRecord.QuoteNumber),
            'The confirmation email should include the quote number.'
        );
        System.assert(
            QuoteApprovalFinalApprovalEmailHandler.emailBodyForTest.contains('Opportunity Name: ' + quoteRecord.Opportunity.Name),
            'The confirmation email should include the opportunity name.'
        );
        System.assert(
            QuoteApprovalFinalApprovalEmailHandler.emailBodyForTest.contains(
                'Opportunity Number: ' + quoteRecord.Opportunity.Rogers_Opp_ID__c
            ),
            'The confirmation email should include the opportunity number.'
        );
        System.assert(
            QuoteApprovalFinalApprovalEmailHandler.emailBodyForTest.contains('/lightning/r/Quote/' + String.valueOf(quoteRecord.Id) + '/view'),
            'The confirmation email should open the quote record.'
        );
        System.assert(
            QuoteApprovalFinalApprovalEmailHandler.emailHtmlBodyForTest.contains('>record</a>'),
            'The HTML confirmation email should show a short record link.'
        );
    }

    @IsTest
    static void ignoresMissingQuoteId() {
        QuoteApprovalFinalApprovalEmailHandler.sentEmailCountForTest = 0;
        QuoteApprovalFinalApprovalEmailHandler.failedEmailCountForTest = 0;
        QuoteApprovalFinalApprovalEmailHandler.recipientIdsForTest.clear();

        Test.startTest();
        QuoteApprovalFinalApprovalEmailHandler.notifyQuoteOwnerApproved(null);
        Test.stopTest();

        System.assertEquals(0, QuoteApprovalFinalApprovalEmailHandler.sentEmailCountForTest);
        System.assertEquals(0, QuoteApprovalFinalApprovalEmailHandler.failedEmailCountForTest);
    }

    private static Quote createQuote(Id opportunityOwnerId, Id quoteOwnerId) {
        String suffix = uniqueSuffix();
        Account account = new Account(
            Name = 'Final Approval Email Account ' + suffix,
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
            FirstName = 'Final',
            LastName = 'Approval ' + suffix,
            AccountId = account.Id,
            Email = 'final.approval.' + suffix + '@example.com',
            Phone = '555-0102',
            Role__c = 'Signatory',
            Title = 'Approver'
        );
        insert contact;

        Id standardPricebookId = Test.getStandardPricebookId();
        Opportunity opportunity = new Opportunity(
            Name = 'Final Approval Email Opportunity',
            AccountId = account.Id,
            OwnerId = opportunityOwnerId,
            Primary_Contact__c = contact.Id,
            Rogers_Opp_ID__c = 'ROGERS-FINAL-EMAIL',
            Pricebook2Id = standardPricebookId,
            StageName = 'Identify',
            CloseDate = Date.today().addDays(30)
        );
        insert opportunity;

        Quote quoteRecord = new Quote(
            Name = 'Final Approval Email Quote',
            OpportunityId = opportunity.Id,
            ContactId = contact.Id,
            Pricebook2Id = standardPricebookId,
            OwnerId = quoteOwnerId,
            Status = 'Approved'
        );
        insert quoteRecord;
        return [
            SELECT Id, Name, QuoteNumber, Opportunity.Name, Opportunity.OwnerId, Opportunity.Rogers_Opp_ID__c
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