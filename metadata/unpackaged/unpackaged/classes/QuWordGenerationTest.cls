@isTest
private class QuWordGenerationTest {

    private static Id buildQuote(Boolean isMeca, Boolean discounted) {
        Account a = new Account(
            Name='Test Account', Phone='4165551234',
            BillingStreet='123 Test St',  BillingCity='Toronto',
            BillingState='Ontario',       BillingPostalCode='M5V 1A1', BillingCountry='Canada',
            ShippingStreet='123 Test St', ShippingCity='Toronto',
            ShippingState='Ontario',      ShippingPostalCode='M5V 1A1', ShippingCountry='Canada');
        if (isMeca) { a.Contract_Type__c = 'MECA'; }
        insert a;

        insert new Contact(LastName='Tester', Title='Director', Email='t@example.com',
                           Phone='4165551234', Role__c='Signatory', AccountId=a.Id);

        Opportunity o = new Opportunity(Name='Test Opp', StageName='Identify',
                                        CloseDate=Date.today().addDays(30), AccountId=a.Id);
        insert o;

        Quote q = new Quote(Name='Test Quote', OpportunityId=o.Id,
                            Pricebook2Id=Test.getStandardPricebookId(),
                            Is_Discounted__c=discounted);
        insert q;

        Product2 lineProd = new Product2(Name='Line Product',  IsActive=true);
        Product2 bundle   = new Product2(Name='Alpha Service', IsActive=true);
        insert new List<Product2>{ lineProd, bundle };

        PricebookEntry pbe = new PricebookEntry(Pricebook2Id=Test.getStandardPricebookId(),
            Product2Id=lineProd.Id, UnitPrice=100, IsActive=true);
        insert pbe;

        insert new List<QuoteLineItem>{
            new QuoteLineItem(QuoteId=q.Id, PricebookEntryId=pbe.Id, Quantity=1, UnitPrice=100,
                              Discount=0, Bundle_Product__c=bundle.Id,
                              Revenue_Type__c='New',      Contract_Period__c=12),
            new QuoteLineItem(QuoteId=q.Id, PricebookEntryId=pbe.Id, Quantity=1, UnitPrice=100,
                              Discount=0, Bundle_Product__c=bundle.Id,
                              Revenue_Type__c='One Time', Contract_Period__c=1)
        };
        return q.Id;
    }

    private static List<ContentDocumentLink> filesOn(Id quoteId) {
        return [SELECT ContentDocument.Title FROM ContentDocumentLink WHERE LinkedEntityId = :quoteId];
    }

    private static Quote reload(Id quoteId) {
        return [SELECT Quote_Number_Text__c, Opportunity.Name FROM Quote WHERE Id = :quoteId];
    }

    @isTest
    static void generatesMecaWordDoc() {
        Id qid = buildQuote(true, false);

        Test.startTest();
        Id docId = QuData_CreateWordQuoteController.createWordQuote(qid);
        Test.stopTest();

        System.assertNotEquals(null, docId, 'Expected a ContentDocumentId');
        List<ContentDocumentLink> links = filesOn(qid);
        System.assertEquals(1, links.size(), 'Expected one Word file on the Quote');
        Quote q = reload(qid);
        String qn = String.isBlank(q.Quote_Number_Text__c) ? 'UnknownQuote' : q.Quote_Number_Text__c;
        System.assertEquals('MSA_' + q.Opportunity.Name + '_' + qn + '_Draft_v1.0',
            links[0].ContentDocument.Title, 'MECA file should be named directly by the controller');
    }

    @isTest
    static void secondDraftIncrementsVersion() {
        Id qid = buildQuote(true, false);

        Test.startTest();
        QuData_CreateWordQuoteController.createWordQuote(qid);
        QuData_CreateWordQuoteController.createWordQuote(qid);
        Test.stopTest();

        Set<String> titles = new Set<String>();
        for (ContentDocumentLink l : filesOn(qid)) { titles.add(l.ContentDocument.Title); }
        Quote q = reload(qid);
        String qn = String.isBlank(q.Quote_Number_Text__c) ? 'UnknownQuote' : q.Quote_Number_Text__c;
        String base = 'MSA_' + q.Opportunity.Name + '_' + qn + '_Draft_v';
        System.assertEquals(2, titles.size(), 'Expected two distinct draft files, got: ' + titles);
        System.assert(titles.contains(base + '1.0'), 'first draft = v1.0, got: ' + titles);
        System.assert(titles.contains(base + '2.0'), 'second draft = v2.0, got: ' + titles);
    }

    @isTest
    static void generatesServiceOrderWordDoc() {
        Id qid = buildQuote(false, false);

        Test.startTest();
        Id docId = QuData_CreateWordQuoteController.createWordQuote(qid);
        Test.stopTest();

        System.assertNotEquals(null, docId, 'Expected a ContentDocumentId');
        List<ContentDocumentLink> links = filesOn(qid);
        System.assertEquals(1, links.size(), 'Expected one Word file on the Quote');
        Quote q = reload(qid);
        String qn = String.isBlank(q.Quote_Number_Text__c) ? 'UnknownQuote' : q.Quote_Number_Text__c;
        System.assertEquals('SO_' + q.Opportunity.Name + '_' + qn + '_Draft_v1.0',
            links[0].ContentDocument.Title, 'Service Order file should be named directly by the controller');
    }

    @isTest
    static void vfActionCreatesAndRedirects() {
        Id qid = buildQuote(true, false);

        Test.setCurrentPage(Page.QuData_CreateWordQuoteAction);
        QuData_CreateWordQuoteController ext =
            new QuData_CreateWordQuoteController(new ApexPages.StandardController(new Quote(Id=qid)));

        Test.startTest();
        PageReference pr = ext.createWord();
        Test.stopTest();

        System.assertNotEquals(null, pr, 'Expected a redirect to the Files related list');
        System.assert(pr.getUrl().contains(String.valueOf(qid)), 'Redirect should target the Quote');
        System.assert(pr.getUrl().contains('AttachedContentDocuments'),
            'Redirect should target the Files related list, got: ' + pr.getUrl());
    }

    @isTest
    static void templateSelectionByIsMeca() {
        System.assert(
            QuData_CreateWordQuoteController.templateFor(true).getUrl().toLowerCase().contains('qumeca'),
            'MECA should select the MECA Word template');
        System.assert(
            QuData_CreateWordQuoteController.templateFor(false).getUrl().toLowerCase().contains('quso'),
            'Non-MECA should select the Service Order Word template');
    }

    @isTest
    static void nullQuoteIdThrows() {
        Boolean threw = false;
        Test.startTest();
        try {
            QuData_CreateWordQuoteController.createWordQuote(null);
        } catch (Exception e) {
            threw = true;
        }
        Test.stopTest();
        System.assert(threw, 'Expected an exception when quoteId is null');
    }

    @isTest
    static void mecaWordControllerExposesData() {
        Id qid = buildQuote(true, true);

        Test.startTest();
        QuQuoteTemplateControllerWord ext =
            new QuQuoteTemplateControllerWord(new ApexPages.StandardController(new Quote(Id=qid)));
        Test.stopTest();

        System.assertEquals(1, ext.getMrcLines().size(), 'Expected one MRC line');
        System.assertEquals(1, ext.getNrcLines().size(), 'Expected one NRC line');

        Map<String, String> c = ext.getContent();
        System.assert(c.containsKey('OPENING'), 'Expected MECA_AMENDMENT content from metadata');
        System.assertEquals('v.1.5', c.get('FOOTER_VERSION'), 'Footer version constant from metadata');
        System.assertEquals(true, ext.getShowDiscount(),
            'A quote with Is_Discounted__c = true should show the Discount column');
        System.assert(String.isNotBlank(ext.getQuoteName()), 'quoteName should be set');
        String qnMeca = reload(qid).Quote_Number_Text__c;
        System.assertEquals(String.isBlank(qnMeca) ? '' : qnMeca, ext.getQuoteNumber(), 'quote number from Quote_Number_Text__c');
        System.assertNotEquals(null, ext.getLogoDataUri(), 'logoDataUri should be returned (may be empty)');
    }

    @isTest
    static void serviceOrderWordControllerExposesData() {
        Id qid = buildQuote(false, false);

        Test.startTest();
        QuQuoteTemplateControllerWord ext =
            new QuQuoteTemplateControllerWord(new ApexPages.StandardController(new Quote(Id=qid)));
        Test.stopTest();

        System.assertEquals(1, ext.getMrcLines().size(), 'Expected one MRC line');
        System.assertEquals(1, ext.getNrcLines().size(), 'Expected one NRC line');
        System.assertEquals(12, ext.getTermMonths(), 'Term = highest Contract_Period__c across lines');

        Map<String, String> c = ext.getContent();
        System.assert(c.containsKey('TERMS_1'), 'Expected SERVICE_ORDER content from metadata');
        System.assertEquals('Version 1.3', c.get('FOOTER_VERSION'), 'Footer version constant from metadata');
        System.assertEquals(false, ext.getShowDiscount(),
            'A non-discounted quote should not show the Discount column');
        System.assert(String.isNotBlank(ext.getQuoteName()), 'quoteName should be set');
        String qnSo = reload(qid).Quote_Number_Text__c;
        System.assertEquals(String.isBlank(qnSo) ? '' : qnSo, ext.getQuoteNumber(), 'quote number from Quote_Number_Text__c');
        System.assertNotEquals(null, ext.getLogoDataUri(), 'logoDataUri should be returned (may be empty)');
    }
}