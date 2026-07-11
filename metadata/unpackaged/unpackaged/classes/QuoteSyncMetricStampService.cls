public with sharing class QuoteSyncMetricStampService {
    @TestVisible
    private static Map<String, String> costTypeRulesForTest;

    public static void stampForSyncedQuoteChanges(List<Opportunity> newRecords, Map<Id, Opportunity> oldMap) {
        Set<Id> quoteIds = new Set<Id>();

        for (Opportunity opp : newRecords) {
            if (opp.SyncedQuoteId == null) {
                continue;
            }

            quoteIds.add(opp.SyncedQuoteId);
        }

        if (quoteIds.isEmpty()) {
            return;
        }

        stampQuoteLineItems(quoteIds);
    }

    private static void stampQuoteLineItems(Set<Id> quoteIds) {
        List<QuoteLineItem> updates = new List<QuoteLineItem>();
        Map<String, String> costTypeRules = loadCostTypeRules();
        Map<String, Schema.SObjectField> qliFields = QuoteLineItem.SObjectType.getDescribe().fields.getMap();
        Boolean canUpdateMrr = isWritableMetricField(qliFields, 'MRR__c');
        Boolean canUpdateNrc = isWritableMetricField(qliFields, 'NRC__c');
        Boolean canUpdateTcv = isWritableMetricField(qliFields, 'TCV__c');

        if (!canUpdateMrr && !canUpdateNrc && !canUpdateTcv) {
            return;
        }

        List<String> selectFields = new List<String>{
            'Id',
            'TotalPrice',
            'UnitPrice',
            'Quantity',
            'Discount',
            'Contract_Period__c',
            'Cost_Type__c'
        };
        addFieldIfPresent(selectFields, qliFields, 'MRR__c');
        addFieldIfPresent(selectFields, qliFields, 'NRC__c');
        addFieldIfPresent(selectFields, qliFields, 'TCV__c');

        String query =
            'SELECT ' + String.join(selectFields, ',') +
            ' FROM QuoteLineItem WHERE QuoteId IN :quoteIds';

        for (QuoteLineItem line : Database.query(query)) {
            Decimal total = resolveTotal(line);
            String metricBucket = resolveMetricBucket(line.Cost_Type__c, costTypeRules);
            Decimal mrr = 0;
            Decimal nrc = 0;

            if (metricBucket == 'NRC') {
                nrc = total;
            } else if (line.Contract_Period__c != null && line.Contract_Period__c > 0) {
                mrr = total / line.Contract_Period__c;
            }

            QuoteLineItem updateLine = new QuoteLineItem(Id = line.Id);
            Boolean changed = false;

            if (canUpdateTcv && valuesDiffer((Decimal) line.get('TCV__c'), total)) {
                updateLine.put('TCV__c', total);
                changed = true;
            }
            if (canUpdateMrr && valuesDiffer((Decimal) line.get('MRR__c'), mrr)) {
                updateLine.put('MRR__c', mrr);
                changed = true;
            }
            if (canUpdateNrc && valuesDiffer((Decimal) line.get('NRC__c'), nrc)) {
                updateLine.put('NRC__c', nrc);
                changed = true;
            }

            if (changed) {
                updates.add(updateLine);
            }
        }

        if (!updates.isEmpty()) {
            update updates;
        }
    }

    private static Boolean isWritableMetricField(Map<String, Schema.SObjectField> fieldsByName, String fieldName) {
        Schema.SObjectField fieldToken = fieldsByName.get(fieldName);
        if (fieldToken == null) {
            return false;
        }

        Schema.DescribeFieldResult fieldDescribe = fieldToken.getDescribe();
        return !fieldDescribe.isCalculated() && !fieldDescribe.isAutoNumber();
    }

    private static void addFieldIfPresent(
        List<String> selectFields,
        Map<String, Schema.SObjectField> fieldsByName,
        String fieldName
    ) {
        if (fieldsByName.containsKey(fieldName)) {
            selectFields.add(fieldName);
        }
    }

    private static Boolean valuesDiffer(Decimal currentValue, Decimal newValue) {
        Decimal currentComparable = currentValue == null ? null : currentValue.setScale(2);
        Decimal newComparable = newValue == null ? null : newValue.setScale(2);
        return currentComparable != newComparable;
    }

    private static Decimal resolveTotal(QuoteLineItem line) {
        if (line.TotalPrice != null) {
            return line.TotalPrice.setScale(2);
        }

        Decimal unitPrice = line.UnitPrice == null ? 0 : line.UnitPrice;
        Decimal quantity = line.Quantity == null ? 0 : line.Quantity;
        Decimal discount = line.Discount == null ? 0 : line.Discount;
        return (unitPrice * quantity * (1 - discount / 100)).setScale(2);
    }

    private static String resolveMetricBucket(String costType, Map<String, String> costTypeRules) {
        if (String.isBlank(costType)) {
            return 'MRR';
        }

        String configuredBucket = costTypeRules.get(costType.trim().toLowerCase());
        return String.isBlank(configuredBucket) ? 'MRR' : configuredBucket;
    }

    private static Map<String, String> loadCostTypeRules() {
        if (Test.isRunningTest() && costTypeRulesForTest != null) {
            return costTypeRulesForTest;
        }

        Map<String, String> rules = new Map<String, String>();

        for (Quote_Metric_Cost_Type_Rule__mdt rule : [
            SELECT Cost_Type_Key__c, Metric_Bucket__c
            FROM Quote_Metric_Cost_Type_Rule__mdt
            WHERE Active__c = true
        ]) {
            if (!String.isBlank(rule.Cost_Type_Key__c) && !String.isBlank(rule.Metric_Bucket__c)) {
                rules.put(rule.Cost_Type_Key__c.trim().toLowerCase(), rule.Metric_Bucket__c.trim().toUpperCase());
            }
        }

        return rules;
    }
}