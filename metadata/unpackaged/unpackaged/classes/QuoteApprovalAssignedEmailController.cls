public without sharing class QuoteApprovalAssignedEmailController {
    public Id quoteId { get; set; }

    private Quote quoteRecord;
    private List<QuoteLineItem> quoteLines;
    private List<LineRow> lineRows;
    private List<SummaryRow> summaryRows;

    public Quote getQuoteRecord() {
        if (quoteRecord == null && quoteId != null) {
            quoteRecord = [
                SELECT Id, Name, QuoteNumber, Quote_Number_Text__c, Rogers_Quote_ID__c, Status,
                    Owner.Name,
                    Account.Owner.Name,
                    Opportunity.Id,
                    Opportunity.Name,
                    Opportunity.Account.Owner.Name,
                    Opportunity.Account.Region__c,
                    Opportunity.Opportunity_Number__c,
                    Opportunity.Rogers_Opp_ID__c
                FROM Quote
                WHERE Id = :quoteId
                LIMIT 1
            ];
        }
        return quoteRecord;
    }

    public String getApprovalUrl() {
        if (quoteId == null) {
            return null;
        }

        return URL.getOrgDomainUrl().toExternalForm()
            + '/lightning/cmp/c__quoteApprovalHistory?c__recordId='
            + EncodingUtil.urlEncode(String.valueOf(quoteId), 'UTF-8');
    }

    public String getQuoteUrl() {
        if (quoteId == null) {
            return null;
        }

        return URL.getOrgDomainUrl().toExternalForm()
            + '/lightning/r/Quote/'
            + EncodingUtil.urlEncode(String.valueOf(quoteId), 'UTF-8')
            + '/view';
    }

    public String getOpportunityUrl() {
        Quote record = getQuoteRecord();
        if (record == null || record.OpportunityId == null) {
            return null;
        }

        return URL.getOrgDomainUrl().toExternalForm()
            + '/lightning/r/Opportunity/'
            + EncodingUtil.urlEncode(String.valueOf(record.OpportunityId), 'UTF-8')
            + '/view';
    }

    public List<QuoteLineItem> getQuoteLines() {
        if (quoteLines == null) {
            quoteLines = quoteId == null
                ? new List<QuoteLineItem>()
                : [
                    SELECT Id, Product2.Name, UnitPrice, ListPrice,
                        MRR__c, Net_MRR__c, Contract_Period__c,
                        Custom_L3_Category__c, Custom_Product_Type__c,
                        Custom_Item_Name__c, Custom_Product_Description__c
                    FROM QuoteLineItem
                    WHERE QuoteId = :quoteId
                    ORDER BY SortOrder, CreatedDate
                    LIMIT 200
                ];
        }
        return quoteLines;
    }

    public List<SummaryRow> getSummaryRows() {
        if (summaryRows == null) {
            Map<String, SummaryRow> rowsByCategory = new Map<String, SummaryRow>();
            for (QuoteLineItem line : getQuoteLines()) {
                String category = firstNonBlank(new List<String>{
                    line.Custom_L3_Category__c,
                    line.Custom_Product_Type__c,
                    line.Product2 == null ? null : line.Product2.Name
                });
                if (!rowsByCategory.containsKey(category)) {
                    rowsByCategory.put(category, new SummaryRow(category));
                }
                rowsByCategory.get(category).addLine(line);
            }
            summaryRows = rowsByCategory.values();
        }
        return summaryRows;
    }

    public List<LineRow> getLineRows() {
        if (lineRows == null) {
            lineRows = new List<LineRow>();
            for (QuoteLineItem line : getQuoteLines()) {
                lineRows.add(new LineRow(line));
            }
        }
        return lineRows;
    }

    public Boolean getHasQuoteLines() {
        return !getQuoteLines().isEmpty();
    }

    public String getQuoteNumber() {
        Quote record = getQuoteRecord();
        return record == null
            ? null
            : firstNonBlank(new List<String>{
                record.Rogers_Quote_ID__c,
                record.Quote_Number_Text__c,
                record.QuoteNumber
            });
    }

    public String getQuoteName() {
        Quote record = getQuoteRecord();
        return record == null ? null : record.Name;
    }

    public String getAccountOwnerName() {
        Quote record = getQuoteRecord();
        if (record == null) {
            return null;
        }
        if (record.Account != null && record.Account.Owner != null) {
            return record.Account.Owner.Name;
        }
        return record.Opportunity == null || record.Opportunity.Account == null || record.Opportunity.Account.Owner == null
            ? null
            : record.Opportunity.Account.Owner.Name;
    }

    public String getQuoteOwnerName() {
        Quote record = getQuoteRecord();
        return record == null || record.Owner == null ? null : record.Owner.Name;
    }

    public String getOpportunityName() {
        Quote record = getQuoteRecord();
        return record == null || record.Opportunity == null ? null : record.Opportunity.Name;
    }

    public String getOpportunityNumber() {
        Quote record = getQuoteRecord();
        return record == null || record.Opportunity == null
            ? null
            : firstNonBlank(new List<String>{
                record.Opportunity.Opportunity_Number__c,
                record.Opportunity.Rogers_Opp_ID__c
            });
    }

    public String getRegion() {
        Quote record = getQuoteRecord();
        return record == null || record.Opportunity == null || record.Opportunity.Account == null
            ? null
            : record.Opportunity.Account.Region__c;
    }

    private static String firstNonBlank(List<String> values) {
        for (String value : values) {
            if (!String.isBlank(value)) {
                return value;
            }
        }
        return '';
    }

    private static Decimal valueOrZero(Decimal value) {
        return value == null ? 0 : value;
    }

    public class SummaryRow {
        public String category { get; set; }
        public Decimal totalMrr { get; set; }
        public Decimal netMrr { get; set; }
        public Decimal term { get; set; }

        public SummaryRow(String category) {
            this.category = category;
            totalMrr = 0;
            netMrr = 0;
            term = null;
        }

        public void addLine(QuoteLineItem line) {
            totalMrr += valueOrZero(line.MRR__c);
            netMrr += valueOrZero(line.Net_MRR__c);
            if (line.Contract_Period__c != null && (term == null || line.Contract_Period__c > term)) {
                term = line.Contract_Period__c;
            }
        }
    }

    public class LineRow {
        public String productName { get; set; }
        public Decimal unitPrice { get; set; }

        public LineRow(QuoteLineItem line) {
            productName = firstNonBlank(new List<String>{
                line.Product2 == null ? null : line.Product2.Name,
                line.Custom_Item_Name__c,
                line.Custom_Product_Description__c
            });
            unitPrice = line.UnitPrice;
        }
    }
}