public class QuData_UpdateQuoteDocumentNameHandler {

    public static void handleAfterInsert(List<ContentDocumentLink> newLinks) {

        Set<Id> quoteIds          = new Set<Id>();
        Map<Id, Id> docToQuoteMap = new Map<Id, Id>();
        for (ContentDocumentLink cdl : newLinks) {
            if (String.valueOf(cdl.LinkedEntityId).startsWith('0Q0')) {
                quoteIds.add(cdl.LinkedEntityId);
                docToQuoteMap.put(cdl.ContentDocumentId, cdl.LinkedEntityId);
            }
        }
        if (docToQuoteMap.isEmpty()) { return; }

        Map<Id, String> docIdToTitle = new Map<Id, String>();
        for (ContentDocument doc : [
                SELECT Id, Title FROM ContentDocument WHERE Id IN :docToQuoteMap.keySet()]) {
            String t = doc.Title;
            if (t != null && (t.startsWith('MSA_') || t.startsWith('SO_'))
                          && t.containsIgnoreCase('completed')) {
                docIdToTitle.put(doc.Id, t);
            }
        }
        if (docIdToTitle.isEmpty()) { return; }

        Map<Id, Quote> quotesMap = new Map<Id, Quote>([
            SELECT Id, Quote_Number_Text__c, Is_MECA__c, Opportunity.Name
            FROM Quote WHERE Id IN :quoteIds
        ]);

        List<ContentDocument> docsToUpdate = new List<ContentDocument>();
        for (Id docId : docIdToTitle.keySet()) {
            Quote q = quotesMap.get(docToQuoteMap.get(docId));
            if (q == null) { continue; }

            String prefix      = q.Is_MECA__c ? 'MSA' : 'SO';
            String oppName     = q.Opportunity != null && q.Opportunity.Name != null ? q.Opportunity.Name : 'UnknownOpp';
            String quoteNumber = String.isNotBlank(q.Quote_Number_Text__c) ? q.Quote_Number_Text__c : 'UnknownQuote';

            docsToUpdate.add(new ContentDocument(
                Id    = docId,
                Title = prefix + '_' + oppName + '_' + quoteNumber + '_Signed'
            ));
        }

        if (!docsToUpdate.isEmpty()) {
            update docsToUpdate;
        }
    }
}