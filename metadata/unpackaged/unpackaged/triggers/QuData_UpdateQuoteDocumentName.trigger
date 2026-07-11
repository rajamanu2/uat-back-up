trigger QuData_UpdateQuoteDocumentName on ContentDocumentLink (after insert) {
    QuData_UpdateQuoteDocumentNameHandler.handleAfterInsert(Trigger.new);
}