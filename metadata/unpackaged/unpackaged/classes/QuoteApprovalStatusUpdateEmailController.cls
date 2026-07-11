public without sharing class QuoteApprovalStatusUpdateEmailController {
    public Id quoteId { get; set; }
    private Quote quoteRecord;

    public Quote getQuoteRecord() {
        if (quoteRecord == null && quoteId != null) {
            quoteRecord = [
                SELECT Id, Name, QuoteNumber, Quote_Number_Text__c, Status, Owner.Name, Account.Owner.Name,
                    Opportunity.Name, Opportunity.Owner.Name, Opportunity.Opportunity_Number__c,
                    Opportunity.Rogers_Opp_ID__c, Opportunity.Account.Region__c
                FROM Quote
                WHERE Id = :quoteId
                LIMIT 1
            ];
        }
        return quoteRecord;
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

    public String getQuoteNumber() {
        Quote record = getQuoteRecord();
        return record == null ? '' : firstNonBlank(new List<String>{ record.Quote_Number_Text__c, record.QuoteNumber });
    }

    public String getQuoteName() {
        Quote record = getQuoteRecord();
        return record == null ? '' : record.Name;
    }

    public String getQuoteStatus() {
        Quote record = getQuoteRecord();
        return record == null ? '' : record.Status;
    }

    public String getOpportunityName() {
        Quote record = getQuoteRecord();
        return record == null || record.Opportunity == null ? '' : record.Opportunity.Name;
    }

    public String getOpportunityNumber() {
        Quote record = getQuoteRecord();
        return record == null || record.Opportunity == null
            ? ''
            : firstNonBlank(new List<String>{
                record.Opportunity.Opportunity_Number__c,
                record.Opportunity.Rogers_Opp_ID__c
            });
    }

    public String getOpportunityOwnerName() {
        Quote record = getQuoteRecord();
        return record == null || record.Opportunity == null || record.Opportunity.Owner == null
            ? ''
            : record.Opportunity.Owner.Name;
    }

    public String getQuoteOwnerName() {
        Quote record = getQuoteRecord();
        return record == null || record.Owner == null ? '' : record.Owner.Name;
    }

    public String getAccountOwnerName() {
        Quote record = getQuoteRecord();
        return record == null || record.Account == null || record.Account.Owner == null
            ? ''
            : record.Account.Owner.Name;
    }

    public String getRegion() {
        Quote record = getQuoteRecord();
        return record == null || record.Opportunity == null || record.Opportunity.Account == null
            ? ''
            : safeValue(record.Opportunity.Account.Region__c);
    }

    private static String firstNonBlank(List<String> values) {
        for (String value : values) {
            if (!String.isBlank(value)) {
                return value;
            }
        }
        return '';
    }

    private static String safeValue(String value) {
        return value == null ? '' : value;
    }
}