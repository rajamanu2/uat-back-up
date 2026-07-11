@IsTest
private class QuoteApprovalApprovedEmailControllerTest {
    @IsTest
    static void buildsApprovedEmailTemplateDataFromQuote() {
        Account account = new Account(
            Name = 'Approved Email Account',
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
        insert account;

        Contact contact = new Contact(
            FirstName = 'Approved',
            LastName = 'Contact',
            AccountId = account.Id,
            Email = 'approval.approved@example.com',
            Phone = '4165550101',
            Role__c = 'Signatory',
            Title = 'Approval Tester'
        );
        insert contact;

        Opportunity opportunity = new Opportunity(
            Name = 'Approved Email Opportunity',
            AccountId = account.Id,
            Primary_Contact__c = contact.Id,
            Opportunity_Number__c = '2606-APPROVED-EMAIL',
            Rogers_Opp_ID__c = 'ROGERS-APPROVED-EMAIL',
            StageName = 'Identify',
            CloseDate = Date.today().addDays(30)
        );
        insert opportunity;
        opportunity = [
            SELECT Id, Opportunity_Number__c
            FROM Opportunity
            WHERE Id = :opportunity.Id
        ];

        Quote quoteRecord = new Quote(
            Name = 'Approved Email Quote',
            OpportunityId = opportunity.Id,
            ContactId = contact.Id,
            Pricebook2Id = Test.getStandardPricebookId(),
            Status = 'Approved'
        );
        insert quoteRecord;

        QuoteApprovalApprovedEmailController controller = new QuoteApprovalApprovedEmailController();
        controller.quoteId = quoteRecord.Id;

        System.assertEquals('Approved Email Quote', controller.getQuoteName());
        System.assert(controller.getQuoteUrl().contains('/lightning/r/Quote/'));
        System.assert(controller.getQuoteUrl().contains(String.valueOf(quoteRecord.Id)));
        System.assert(
            controller.getOpportunityName().contains('Approved Email Opportunity'),
            'The approved email controller should expose the quote opportunity name.'
        );
        System.assertEquals(opportunity.Opportunity_Number__c, controller.getOpportunityNumber());
        System.assert(controller.getQuoteOwnerName() == null || controller.getQuoteOwnerName().length() > 0);
        System.assert(controller.getAccountOwnerName() == null || controller.getAccountOwnerName().length() > 0);
        System.assertEquals('Central', controller.getRegion());
        System.assertEquals('Approved Email Quote', controller.getQuoteName());
    }

    @IsTest
    static void handlesBlankQuoteId() {
        QuoteApprovalApprovedEmailController controller = new QuoteApprovalApprovedEmailController();

        System.assertEquals(null, controller.getQuoteUrl());
        System.assertEquals(null, controller.getQuoteName());
        System.assertEquals(null, controller.getQuoteNumber());
        System.assertEquals(null, controller.getQuoteOwnerName());
        System.assertEquals(null, controller.getAccountOwnerName());
        System.assertEquals(null, controller.getOpportunityName());
        System.assertEquals(null, controller.getOpportunityNumber());
        System.assertEquals(null, controller.getRegion());
    }
}