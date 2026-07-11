@IsTest
private class QuoteSyncMetricStampServiceTest {
    @IsTest
    static void stampsMetricsWhenQuoteStartsSyncing() {
        Account account = new Account(Name = 'Metric Test Account');
        insert account;

        Opportunity opp = new Opportunity(
            Name = 'Metric Test Opportunity',
            AccountId = account.Id,
            StageName = 'Prospecting',
            CloseDate = Date.today().addDays(30),
            Expected_MRR__c = 0,
            Net_New_MRR__c = 0
            //Total_NRC__c = 0
        );
        insert opp;

        Product2 product = new Product2(Name = 'Metric Test Product', IsActive = true);
        insert product;

        PricebookEntry entry = new PricebookEntry(
            Pricebook2Id = Test.getStandardPricebookId(),
            Product2Id = product.Id,
            UnitPrice = 100,
            IsActive = true
        );
        insert entry;

        Quote quote = new Quote(
            Name = 'Metric Test Quote',
            OpportunityId = opp.Id,
            Pricebook2Id = Test.getStandardPricebookId(),
            ExpirationDate = Date.today().addDays(30)
        );
        insert quote;

        QuoteLineItem recurringLine = new QuoteLineItem(
            QuoteId = quote.Id,
            PricebookEntryId = entry.Id,
            Quantity = 2,
            UnitPrice = 100,
            Discount = 0,
            Contract_Period__c = 12,
            Cost_Type__c = 'Recurring'
        );
        QuoteLineItem oneTimeLine = new QuoteLineItem(
            QuoteId = quote.Id,
            PricebookEntryId = entry.Id,
            Quantity = 1,
            UnitPrice = 100,
            Contract_Period__c = 1,
            Cost_Type__c = 'One Time'
        );
        insert new List<QuoteLineItem>{ recurringLine, oneTimeLine };

        Map<Id, QuoteLineItem> savedLines = new Map<Id, QuoteLineItem>([
            SELECT TotalPrice, Contract_Period__c
            FROM QuoteLineItem
            WHERE Id IN :new Set<Id>{ recurringLine.Id, oneTimeLine.Id }
        ]);
        Decimal expectedRecurringTotal = savedLines.get(recurringLine.Id).TotalPrice.setScale(2);
        Decimal expectedRecurringMrr = (expectedRecurringTotal / savedLines.get(recurringLine.Id).Contract_Period__c).setScale(2);
        Decimal expectedOneTimeTotal = savedLines.get(oneTimeLine.Id).TotalPrice.setScale(2);

        QuoteSyncMetricStampService.costTypeRulesForTest = new Map<String, String>{
            'recurring' => 'MRR',
            'one time' => 'NRC'
        };

        Test.startTest();
        opp.SyncedQuoteId = quote.Id;
        update opp;
        Test.stopTest();

        Map<String, Schema.SObjectField> qliFields = QuoteLineItem.SObjectType.getDescribe().fields.getMap();
        List<String> metricFields = new List<String>{ 'Id' };
        Boolean canUpdateTcv = addWritableMetricField(metricFields, qliFields, 'TCV__c');
        Boolean canUpdateMrr = addWritableMetricField(metricFields, qliFields, 'MRR__c');
        Boolean canUpdateNrc = addWritableMetricField(metricFields, qliFields, 'NRC__c');

        if (!canUpdateTcv && !canUpdateMrr && !canUpdateNrc) {
            return;
        }

        Set<Id> lineIds = new Set<Id>{ recurringLine.Id, oneTimeLine.Id };
        List<QuoteLineItem> metricLines = Database.query(
            'SELECT ' + String.join(metricFields, ',') +
            ' FROM QuoteLineItem WHERE Id IN :lineIds'
        );
        Map<Id, QuoteLineItem> linesById = new Map<Id, QuoteLineItem>(metricLines);

        if (canUpdateTcv) {
            System.assertEquals(expectedRecurringTotal, ((Decimal) linesById.get(recurringLine.Id).get('TCV__c')).setScale(2));
            System.assertEquals(expectedOneTimeTotal, ((Decimal) linesById.get(oneTimeLine.Id).get('TCV__c')).setScale(2));
        }
        if (canUpdateMrr) {
            System.assertEquals(expectedRecurringMrr, ((Decimal) linesById.get(recurringLine.Id).get('MRR__c')).setScale(2));
            System.assertEquals(0, ((Decimal) linesById.get(oneTimeLine.Id).get('MRR__c')).setScale(2));
        }
        if (canUpdateNrc) {
            System.assertEquals(0, ((Decimal) linesById.get(recurringLine.Id).get('NRC__c')).setScale(2));
            System.assertEquals(expectedOneTimeTotal, ((Decimal) linesById.get(oneTimeLine.Id).get('NRC__c')).setScale(2));
        }
    }

    private static Boolean addWritableMetricField(
        List<String> metricFields,
        Map<String, Schema.SObjectField> fieldsByName,
        String fieldName
    ) {
        Schema.SObjectField fieldToken = fieldsByName.get(fieldName);
        Boolean canUpdate = false;
        if (fieldToken != null) {
            Schema.DescribeFieldResult fieldDescribe = fieldToken.getDescribe();
            canUpdate = !fieldDescribe.isCalculated() && !fieldDescribe.isAutoNumber();
        }
        if (canUpdate) {
            metricFields.add(fieldName);
        }
        return canUpdate;
    }
}