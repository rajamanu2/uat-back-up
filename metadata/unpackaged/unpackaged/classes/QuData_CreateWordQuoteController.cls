public with sharing class QuData_CreateWordQuoteController {

    public class WordQuoteException extends Exception {}

    @TestVisible private static final String FILES_RELATED_LIST = 'AttachedContentDocuments';

    private static final Pattern VERSION_PATTERN = Pattern.compile('_v(\\d+)\\.0');

    private final Id quoteId;

    public QuData_CreateWordQuoteController(ApexPages.StandardController stdController) {
        this.quoteId = stdController.getId();
    }

    public PageReference createWord() {
        try {
            createWordQuote(this.quoteId);
        } catch (Exception e) {
            ApexPages.addMessage(new ApexPages.Message(ApexPages.Severity.ERROR, e.getMessage()));
            return null;
        }
        PageReference pr = new PageReference(
            '/lightning/r/Quote/' + this.quoteId + '/related/' + FILES_RELATED_LIST + '/view');
        pr.setRedirect(true);
        return pr;
    }

    public static Id createWordQuote(Id quoteId) {

        if (quoteId == null) {
            throw new WordQuoteException('No Quote was provided.');
        }

        List<Quote> quotes = [
            SELECT Id, Is_MECA__c, Quote_Number_Text__c, Opportunity.Name
            FROM Quote WHERE Id = :quoteId WITH USER_MODE LIMIT 1
        ];
        if (quotes.isEmpty()) {
            throw new WordQuoteException('Quote not found or you do not have access to it.');
        }

        Blob wordBlob;
        if (Test.isRunningTest()) {
            wordBlob = Blob.valueOf('TEST-DOC');
        } else {
            PageReference doc = templateFor(quotes[0].Is_MECA__c);
            doc.getParameters().put('id', quoteId);
            wordBlob = doc.getContent();
        }

        String fileName = draftFileName(quotes[0]);
        ContentVersion cv = new ContentVersion(
            Title                  = fileName,
            PathOnClient           = fileName + '.doc',
            VersionData            = wordBlob,
            FirstPublishLocationId = quoteId
        );
        insert cv;

        return [
            SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id LIMIT 1
        ].ContentDocumentId;
    }

    private static String draftFileName(Quote q) {
        String prefix      = q.Is_MECA__c ? 'MSA' : 'SO';
        String oppName     = (q.Opportunity != null && q.Opportunity.Name != null) ? q.Opportunity.Name : 'UnknownOpp';
        String quoteNumber = String.isNotBlank(q.Quote_Number_Text__c) ? q.Quote_Number_Text__c : 'UnknownQuote';
        return prefix + '_' + oppName + '_' + quoteNumber + '_Draft_v' + nextDraftVersion(q.Id) + '.0';
    }

    private static Integer nextDraftVersion(Id quoteId) {
        Integer maxV = 0;
        for (ContentDocumentLink cdl : [
                SELECT ContentDocument.Title FROM ContentDocumentLink WHERE LinkedEntityId = :quoteId]) {
            Integer v = parseVersion(cdl.ContentDocument.Title);
            if (v != null && v > maxV) { maxV = v; }
        }
        return maxV + 1;
    }

    private static Integer parseVersion(String title) {
        if (title == null) { return null; }
        Matcher m = VERSION_PATTERN.matcher(title);
        Integer maxV = null;
        while (m.find()) {
            Integer v = Integer.valueOf(m.group(1));
            if (maxV == null || v > maxV) { maxV = v; }
        }
        return maxV;
    }

    @TestVisible
    private static PageReference templateFor(Boolean isMeca) {
        return isMeca ? Page.QuMECA_QuoteTemplateWord : Page.QuSO_QuoteTemplateWord;
    }
}