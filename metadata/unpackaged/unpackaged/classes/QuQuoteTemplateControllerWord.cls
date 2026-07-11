public with sharing class QuQuoteTemplateControllerWord {

    private static final String REVENUE_TYPE_ONE_TIME = 'One Time';
    private static final String DOC_KEY_MECA          = 'MECA_AMENDMENT';
    private static final String DOC_KEY_SERVICE_ORDER = 'SERVICE_ORDER';

    private final Id quoteId;

    private List<QuoteLineItem> mrcLines = new List<QuoteLineItem>();
    private List<QuoteLineItem> nrcLines = new List<QuoteLineItem>();
    private Map<String, String> content  = new Map<String, String>();
    private Integer termMonths;
    private Boolean showDiscount = false;
    private String  quoteName    = 'Qu Quote';
    private String  quoteNumber  = '';
    private String  logoDataUri  = '';
    private String  accountName  = '';

    public QuQuoteTemplateControllerWord(ApexPages.StandardController stdController) {
        this.quoteId = stdController.getId();
        Boolean isMeca = loadQuoteHeader();
        loadLines();
        loadContent(isMeca ? DOC_KEY_MECA : DOC_KEY_SERVICE_ORDER);
        loadLogoDataUri();
    }

    private Boolean loadQuoteHeader() {
        if (quoteId == null) { return false; }
        Boolean isMeca = false;
        try {
            for (Quote q : [
                SELECT Name, Quote_Number_Text__c, Is_MECA__c, Is_Discounted__c, Account.Name
                FROM Quote WHERE Id = :quoteId LIMIT 1
            ]) {
                if (String.isNotBlank(q.Name)) {
                    quoteName = q.Name.replaceAll('[\\\\/:*?"<>|]', '_');
                }
                if (String.isNotBlank(q.Quote_Number_Text__c)) {
                    quoteNumber = q.Quote_Number_Text__c;
                }
                accountName  = (q.Account != null && q.Account.Name != null) ? q.Account.Name : '';
                showDiscount = (q.Is_Discounted__c == true);
                isMeca       = (q.Is_MECA__c == true);
            }
        } catch (Exception e) {
            System.debug('QuQuoteTemplateControllerWord.loadQuoteHeader: ' + e.getMessage());
        }
        return isMeca;
    }

    private void loadLines() {
        if (quoteId == null) { return; }
        for (QuoteLineItem li : [
            SELECT Revenue_Type__c, Contract_Period__c, Quantity, MRR__c, Total_Price__c,
                   ListPrice, Custom_List_Price__c, UnitPrice, Discount, Description,
                   Is_Custom_Line_Item__c, Custom_Item_Name__c,
                   PricebookEntry.Name, Bundle_Product__r.Name
            FROM QuoteLineItem
            WHERE QuoteId = :quoteId
            ORDER BY Bundle_Product__r.Name ASC NULLS LAST, Revenue_Type__c ASC NULLS LAST
        ]) {
            if (li.Contract_Period__c != null) {
                Integer t = li.Contract_Period__c.intValue();
                if (termMonths == null || t > termMonths) { termMonths = t; }
            }
            if (li.Revenue_Type__c == REVENUE_TYPE_ONE_TIME) {
                nrcLines.add(li);
            } else {
                mrcLines.add(li);
            }
        }
    }

    private void loadContent(String docKey) {
        Map<String, String> raw = new Map<String, String>();
        for (Qu_Document_Content__mdt c : [
                SELECT Key__c, Body__c FROM Qu_Document_Content__mdt WHERE Document__c = :docKey]) {
            raw.put(c.Key__c, c.Body__c == null ? '' : c.Body__c);
        }

        String agreementDate = '<span style="background:yellow"><strong>DATE</strong></span>';
        String companyName   = raw.containsKey('COMPANY_NAME') ? raw.get('COMPANY_NAME') : '';

        for (String k : raw.keySet()) {
            content.put(k, raw.get(k)
                .replace('{AccountName}',   accountName)
                .replace('{CompanyName}',   companyName)
                .replace('{AgreementDate}', agreementDate));
        }
    }

    private void loadLogoDataUri() {
        try {
            List<StaticResource> resources = [
                SELECT Body, ContentType FROM StaticResource WHERE Name = 'QuLogo' LIMIT 1];
            if (!resources.isEmpty()) {
                StaticResource sr = resources[0];
                String mediaType = String.isNotBlank(sr.ContentType) ? sr.ContentType : 'image/png';
                logoDataUri = 'data:' + mediaType + ';base64,' + EncodingUtil.base64Encode(sr.Body);
            }
        } catch (Exception e) {
            System.debug('QuQuoteTemplateControllerWord.loadLogoDataUri: ' + e.getMessage());
        }
    }

    public List<QuoteLineItem> getMrcLines()     { return mrcLines;     }
    public List<QuoteLineItem> getNrcLines()     { return nrcLines;     }
    public Map<String, String> getContent()      { return content;      }
    public Integer             getTermMonths()   { return termMonths;   }
    public Boolean             getShowDiscount() { return showDiscount; }
    public String              getQuoteName()    { return quoteName;    }
    public String              getQuoteNumber()  { return quoteNumber;  }
    public String              getLogoDataUri()  { return logoDataUri;  }
}