@isTest
private class QuData_UpdateQuoteDocumentNameTest {

    private static Account createAccount(String name, String contractType) {
        Account acc = new Account(
            Name              = name,
            Contract_Type__c  = contractType,
            Phone             = '4165551234',
            BillingStreet     = '123 Test St', BillingCity = 'Toronto',
            BillingState      = 'Ontario', BillingPostalCode = 'M5V 1A1', BillingCountry = 'Canada',
            ShippingStreet    = '123 Test St', ShippingCity = 'Toronto',
            ShippingState     = 'Ontario', ShippingPostalCode = 'M5V 1A1', ShippingCountry = 'Canada'
        );
        Database.DMLOptions dml = new Database.DMLOptions();
        dml.DuplicateRuleHeader.allowSave = true;
        dml.DuplicateRuleHeader.runAsCurrentUser = true;
        Database.insert(acc, dml);
        return acc;
    }

    private static void createContact(Id accountId) {
        insert new Contact(LastName='Test Contact', Title='Director', Email='tester@example.com',
                           Phone='4165551234', Role__c='Signatory', AccountId=accountId);
    }

    private static Opportunity createOpportunity(String name, Id accountId) {
        Opportunity opp = new Opportunity(Name=name, AccountId=accountId,
                                          StageName='Identify', CloseDate=Date.today().addDays(30));
        insert opp;
        return opp;
    }

    private static Quote createQuote(Id oppId) {
        Quote q = new Quote(Name='Test Quote', OpportunityId=oppId);
        insert q;
        return [SELECT Id, Quote_Number_Text__c, Opportunity.Name FROM Quote WHERE Id = :q.Id];
    }

    private static ContentVersion createContentVersion(String title, Id linkedEntityId) {
        ContentVersion cv = new ContentVersion(
            Title=title, PathOnClient=title + '.doc',
            VersionData=Blob.valueOf('Test file content'), IsMajorVersion=true);
        insert cv;
        cv = [SELECT Id, ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id];
        insert new ContentDocumentLink(ContentDocumentId=cv.ContentDocumentId,
            LinkedEntityId=linkedEntityId, ShareType='V', Visibility='AllUsers');
        return cv;
    }

    private static String titleOf(Id contentDocumentId) {
        return [SELECT Title FROM ContentDocument WHERE Id = :contentDocumentId].Title;
    }

    @isTest
    static void mecaCompletedReturnRenamedToSigned() {
        Account acc = createAccount('Omega Corp', 'MECA');
        createContact(acc.Id);
        Quote q = createQuote(createOpportunity('Omega Corp Deal', acc.Id).Id);

        Test.startTest();
        ContentVersion cv = createContentVersion('MSA_Old Name_Q-00042_Draft_v1.0 completed', q.Id);
        Test.stopTest();

        String qn = String.isBlank(q.Quote_Number_Text__c) ? 'UnknownQuote' : q.Quote_Number_Text__c;
        System.assertEquals('MSA_' + q.Opportunity.Name + '_' + qn + '_Signed', titleOf(cv.ContentDocumentId),
            'A returning MSA_ file containing "completed" should be renamed with the _Signed suffix');
    }

    @isTest
    static void serviceOrderCompletedReturnRenamedToSigned() {
        Account acc = createAccount('Beta Industries', 'Standard');
        createContact(acc.Id);
        Quote q = createQuote(createOpportunity('Beta Industries Deal', acc.Id).Id);

        Test.startTest();
        ContentVersion cv = createContentVersion('SO_Old Name_Q-00042_Draft_v1.0 completed', q.Id);
        Test.stopTest();

        String qn = String.isBlank(q.Quote_Number_Text__c) ? 'UnknownQuote' : q.Quote_Number_Text__c;
        System.assertEquals('SO_' + q.Opportunity.Name + '_' + qn + '_Signed', titleOf(cv.ContentDocumentId),
            'A returning SO_ file containing "completed" should be renamed with the _Signed suffix');
    }

    @isTest
    static void freshDraftNotTouched() {
        Account acc = createAccount('Acme Corp', 'MECA');
        createContact(acc.Id);
        Quote q = createQuote(createOpportunity('Acme Corp Deal', acc.Id).Id);
        String draftTitle = 'MSA_' + q.Opportunity.Name + '_' + q.Quote_Number_Text__c + '_Draft_v1.0';

        Test.startTest();
        ContentVersion cv = createContentVersion(draftTitle, q.Id);
        Test.stopTest();

        System.assertEquals(draftTitle, titleOf(cv.ContentDocumentId),
            'A draft (no "completed") must be left unchanged by the trigger');
    }

    @isTest
    static void unrelatedFileNotRenamed() {
        Account acc = createAccount('Gamma LLC', 'MECA');
        createContact(acc.Id);
        Quote q = createQuote(createOpportunity('Gamma LLC Deal', acc.Id).Id);
        String title = 'SomeOtherDocument completed';

        Test.startTest();
        ContentVersion cv = createContentVersion(title, q.Id);
        Test.stopTest();

        System.assertEquals(title, titleOf(cv.ContentDocumentId),
            'A non MSA_/SO_ file must not be renamed even if it says "completed"');
    }

    @isTest
    static void completedFileLinkedToNonQuoteNotRenamed() {
        Account acc = createAccount('Delta Co', 'MECA');
        createContact(acc.Id);
        Opportunity opp = createOpportunity('Delta Co Deal', acc.Id);
        String title = 'MSA_X_Y_Draft_v1.0 completed';

        Test.startTest();
        ContentVersion cv = createContentVersion(title, opp.Id);
        Test.stopTest();

        System.assertEquals(title, titleOf(cv.ContentDocumentId),
            'A completed file linked to a non-Quote record must not be renamed');
    }
}