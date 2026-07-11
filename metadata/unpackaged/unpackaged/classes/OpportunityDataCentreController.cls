public with sharing class OpportunityDataCentreController {
    @AuraEnabled(cacheable=true)
    public static Summary getDataCentreSummary(Id opportunityId) {
        Summary summary = new Summary();
        summary.rows = new List<DataCentreRow>();

        if (opportunityId == null) {
            summary.message = 'Opportunity was not found.';
            return summary;
        }

        Id syncedQuoteId = getSyncedQuoteId(opportunityId);
        summary.quoteId = syncedQuoteId;

        if (syncedQuoteId == null) {
            summary.message = 'No synced quote found for this opportunity.';
            return summary;
        }

        List<QuoteLineItem> quoteLines = [
            SELECT Id, Product2Id, Product2.Name, Quantity, TotalPrice, Data_Center__c
            FROM QuoteLineItem
            WHERE QuoteId = :syncedQuoteId
            ORDER BY Data_Center__c ASC, Product2.Name ASC
        ];

        if (quoteLines.isEmpty()) {
            summary.message = 'No data centres selected on synced quote lines.';
            return summary;
        }

        Set<Id> quoteLineProductIds = new Set<Id>();
        for (QuoteLineItem quoteLine : quoteLines) {
            if (quoteLine.Product2Id != null) {
                quoteLineProductIds.add(quoteLine.Product2Id);
            }
        }

        Set<Id> cabinetProductIds = getProductIdsByGroup(quoteLineProductIds, 'Cabinets');
        if (cabinetProductIds.isEmpty()) {
            cabinetProductIds = getFallbackCabinetProductIds(quoteLineProductIds);
        }

        Set<Id> kvaProductIds = getProductIdsByGroup(quoteLineProductIds, 'kVA');
        if (kvaProductIds.isEmpty()) {
            kvaProductIds = getFallbackKvaProductIds(quoteLineProductIds);
        }

        Map<String, DataCentreAccumulator> totalsByDataCentre = new Map<String, DataCentreAccumulator>();
        for (QuoteLineItem quoteLine : quoteLines) {
            Boolean isCabinetLine = cabinetProductIds.contains(quoteLine.Product2Id);
            String dataCentre = quoteLine.Data_Center__c;
            if (!isCabinetLine || String.isBlank(dataCentre)) {
                continue;
            }

            if (!totalsByDataCentre.containsKey(dataCentre)) {
                totalsByDataCentre.put(dataCentre, new DataCentreAccumulator());
            }

            DataCentreAccumulator totals = totalsByDataCentre.get(dataCentre);
            if (isCabinetLine) {
                totals.cabinets += quoteLine.Quantity == null ? 0 : quoteLine.Quantity;
            }
        }

        for (QuoteLineItem quoteLine : quoteLines) {
            if (!kvaProductIds.contains(quoteLine.Product2Id)) {
                continue;
            }

            String dataCentre = getDataCentreForLine(quoteLine, true);
            if (String.isBlank(dataCentre)) {
                continue;
            }

            if (!totalsByDataCentre.containsKey(dataCentre)) {
                totalsByDataCentre.put(dataCentre, new DataCentreAccumulator());
            }

            DataCentreAccumulator totals = totalsByDataCentre.get(dataCentre);
            totals.kva += quoteLine.Quantity == null ? 0 : quoteLine.Quantity;
            totals.kvaPrice += quoteLine.TotalPrice == null ? 0 : quoteLine.TotalPrice;
        }

        if (totalsByDataCentre.isEmpty()) {
            summary.message = 'No data centres selected on synced quote lines.';
            return summary;
        }

        List<String> dataCentres = new List<String>(totalsByDataCentre.keySet());
        dataCentres.sort();
        for (String dataCentre : dataCentres) {
            DataCentreAccumulator totals = totalsByDataCentre.get(dataCentre);
            summary.rows.add(new DataCentreRow(
                dataCentre,
                totals.cabinets,
                formatOptionalNumber(totals.cabinets),
                totals.kva,
                formatOptionalNumber(totals.kva),
                totals.kvaPrice,
                formatOptionalMoney(totals.kvaPrice)
            ));
        }

        return summary;
    }

    private static Id getSyncedQuoteId(Id opportunityId) {
        List<Opportunity> opportunities = [
            SELECT Id, SyncedQuoteId
            FROM Opportunity
            WHERE Id = :opportunityId
            LIMIT 1
        ];

        if (opportunities.isEmpty()) {
            return null;
        }

        if (opportunities[0].SyncedQuoteId != null) {
            return opportunities[0].SyncedQuoteId;
        }

        List<Quote> syncingQuotes = [
            SELECT Id
            FROM Quote
            WHERE OpportunityId = :opportunityId
                AND IsSyncing = true
            ORDER BY LastModifiedDate DESC
            LIMIT 1
        ];

        return syncingQuotes.isEmpty() ? null : syncingQuotes[0].Id;
    }

    private static Set<Id> getProductIdsByGroup(Set<Id> quoteLineProductIds, String groupName) {
        Set<Id> productIds = new Set<Id>();
        if (quoteLineProductIds == null || quoteLineProductIds.isEmpty()) {
            return productIds;
        }

        for (Product_to_Product_Relation__c relation : [
            SELECT Child_Product__c
            FROM Product_to_Product_Relation__c
            WHERE Child_Product__c IN :quoteLineProductIds
                AND Product_Group__r.Name = :groupName
        ]) {
            productIds.add(relation.Child_Product__c);
        }

        return productIds;
    }

    private static String getDataCentreForLine(QuoteLineItem quoteLine, Boolean isKvaLine) {
        if (!String.isBlank(quoteLine.Data_Center__c)) {
            return quoteLine.Data_Center__c;
        }

        if (!isKvaLine || quoteLine.Product2 == null || String.isBlank(quoteLine.Product2.Name)) {
            return null;
        }

        return inferDataCentreFromKvaProductName(quoteLine.Product2.Name);
    }

    private static String inferDataCentreFromKvaProductName(String productName) {
        String marker = 'Server Co-location ';
        String suffix = ' - 1kVA';
        Integer markerIndex = productName.indexOf(marker);
        Integer suffixIndex = productName.indexOf(suffix);
        if (markerIndex < 0 || suffixIndex <= markerIndex + marker.length()) {
            return null;
        }

        String rawDataCentre = productName.substring(markerIndex + marker.length(), suffixIndex).trim();
        return formatDataCentreLabel(rawDataCentre);
    }

    private static String formatDataCentreLabel(String rawDataCentre) {
        if (String.isBlank(rawDataCentre)) {
            return null;
        }

        if (rawDataCentre.length() == 1) {
            return rawDataCentre.toUpperCase();
        }

        return rawDataCentre.substring(0, 1).toUpperCase() + rawDataCentre.substring(1).toLowerCase();
    }

    private static Set<Id> getFallbackCabinetProductIds(Set<Id> productIds) {
        Set<Id> cabinetProductIds = new Set<Id>();
        if (productIds == null || productIds.isEmpty()) {
            return cabinetProductIds;
        }

        for (Product2 product : [
            SELECT Id
            FROM Product2
            WHERE Id IN :productIds
                AND Name LIKE '%Cabinet%'
        ]) {
            cabinetProductIds.add(product.Id);
        }

        return cabinetProductIds;
    }

    private static Set<Id> getFallbackKvaProductIds(Set<Id> productIds) {
        Set<Id> kvaProductIds = new Set<Id>();
        if (productIds == null || productIds.isEmpty()) {
            return kvaProductIds;
        }

        for (Product2 product : [
            SELECT Id
            FROM Product2
            WHERE Id IN :productIds
                AND Name LIKE '%kVA%'
        ]) {
            kvaProductIds.add(product.Id);
        }

        return kvaProductIds;
    }

    private static String formatNumber(Decimal value) {
        if (value == null) {
            return '0';
        }

        String label = String.valueOf(value.setScale(2));
        if (label.endsWith('.00')) {
            return label.substring(0, label.length() - 3);
        }
        if (label.endsWith('0')) {
            return label.substring(0, label.length() - 1);
        }
        return label;
    }

    private static String formatMoney(Decimal value) {
        if (value == null) {
            return '0.00';
        }

        return String.valueOf(value.setScale(2));
    }

    private static String formatOptionalNumber(Decimal value) {
        if (value == null || value == 0) {
            return '';
        }

        return formatNumber(value);
    }

    private static String formatOptionalMoney(Decimal value) {
        if (value == null || value == 0) {
            return '';
        }

        return formatMoney(value);
    }

    private class DataCentreAccumulator {
        Decimal cabinets = 0;
        Decimal kva = 0;
        Decimal kvaPrice = 0;
    }

    public class Summary {
        @AuraEnabled public Id quoteId { get; set; }
        @AuraEnabled public String message { get; set; }
        @AuraEnabled public List<DataCentreRow> rows { get; set; }
    }

    public class DataCentreRow {
        @AuraEnabled public String dataCentre { get; set; }
        @AuraEnabled public Decimal cabinets { get; set; }
        @AuraEnabled public String cabinetsLabel { get; set; }
        @AuraEnabled public Decimal kva { get; set; }
        @AuraEnabled public String kvaLabel { get; set; }
        @AuraEnabled public Decimal kvaPrice { get; set; }
        @AuraEnabled public String kvaPriceLabel { get; set; }

        public DataCentreRow(
            String dataCentre,
            Decimal cabinets,
            String cabinetsLabel,
            Decimal kva,
            String kvaLabel,
            Decimal kvaPrice,
            String kvaPriceLabel
        ) {
            this.dataCentre = dataCentre;
            this.cabinets = cabinets;
            this.cabinetsLabel = cabinetsLabel;
            this.kva = kva;
            this.kvaLabel = kvaLabel;
            this.kvaPrice = kvaPrice;
            this.kvaPriceLabel = kvaPriceLabel;
        }
    }
}