public without sharing class QuoteApprovalOppOwnerEmailHandler {
    private static final String EMAIL_TEMPLATE_DEVELOPER_NAME = 'Quote_Approval_Status_Update';
    private static final Set<String> NOTIFIABLE_STATUSES = new Set<String>{ 'Needs Review', 'In Review', 'Rejected' };

    @TestVisible
    private static Integer sentEmailCountForTest = 0;
    @TestVisible
    private static Integer failedEmailCountForTest = 0;
    @TestVisible
    private static String emailSubjectForTest;
    @TestVisible
    private static String emailBodyForTest;
    @TestVisible
    private static String emailHtmlBodyForTest;
    @TestVisible
    private static Id orgWideEmailAddressIdForTest;
    @TestVisible
    private static Id recipientIdForTest;
    @TestVisible
    private static Set<Id> recipientIdsForTest = new Set<Id>();
    @TestVisible
    private static String emailTemplateSubjectForTest;
    @TestVisible
    private static String emailTemplateBodyForTest;
    @TestVisible
    private static Set<String> notifiedStatusKeysForTest = new Set<String>();

    public static void notifyStatusUpdates(List<Quote> newQuotes, Map<Id, Quote> oldQuoteMap) {
        if (newQuotes == null || oldQuoteMap == null || newQuotes.isEmpty()) {
            return;
        }

        Map<Id, String> changedStatusesByQuoteId = new Map<Id, String>();
        for (Quote quoteRecord : newQuotes) {
            Quote oldQuote = oldQuoteMap.get(quoteRecord.Id);
            if (oldQuote == null || quoteRecord.Status == oldQuote.Status) {
                continue;
            }

            if (NOTIFIABLE_STATUSES.contains(quoteRecord.Status)) {
                changedStatusesByQuoteId.put(quoteRecord.Id, quoteRecord.Status);
            }
        }

        if (changedStatusesByQuoteId.isEmpty()) {
            return;
        }

        for (Quote quoteRecord : [
            SELECT Id, Name, QuoteNumber, Status, OwnerId, Owner.Name,
                Account.OwnerId,
                Opportunity.OwnerId, Opportunity.Owner.Name, Opportunity.Name, Opportunity.Rogers_Opp_ID__c,
                Opportunity.Account.OwnerId
            FROM Quote
            WHERE Id IN :changedStatusesByQuoteId.keySet()
        ]) {
            quoteRecord.Status = changedStatusesByQuoteId.get(quoteRecord.Id);
            Set<Id> recipientIds = resolveRecipientIds(quoteRecord);
            if (recipientIds.isEmpty()) {
                continue;
            }
            if (!markStatusForNotification(quoteRecord.Id, quoteRecord.Status)) {
                continue;
            }

            sendEmailSafely(quoteRecord, recipientIds);
        }
    }

    public static void notifyCurrentStatus(Id quoteId) {
        if (quoteId == null) {
            return;
        }

        List<Quote> quotes = [
            SELECT Id, Name, QuoteNumber, Status, OwnerId, Owner.Name,
                Account.OwnerId,
                Opportunity.OwnerId, Opportunity.Owner.Name, Opportunity.Name, Opportunity.Rogers_Opp_ID__c,
                Opportunity.Account.OwnerId
            FROM Quote
            WHERE Id = :quoteId
            LIMIT 1
        ];
        if (quotes.isEmpty() || !NOTIFIABLE_STATUSES.contains(quotes[0].Status)) {
            return;
        }

        Set<Id> recipientIds = resolveRecipientIds(quotes[0]);
        if (recipientIds.isEmpty() || !markStatusForNotification(quotes[0].Id, quotes[0].Status)) {
            return;
        }

        sendEmailSafely(quotes[0], recipientIds);
    }

    private static void sendEmailSafely(Quote quoteRecord, Set<Id> recipientIds) {
        try {
            sendEmail(quoteRecord, recipientIds);
        } catch (Exception error) {
            if (Test.isRunningTest()) {
                failedEmailCountForTest++;
            }
            System.debug(LoggingLevel.WARN, 'Quote approval status email failed: ' + error.getMessage());
        }
    }

    private static void sendEmail(Quote quoteRecord, Set<Id> recipientIds) {
        String quoteUrl = buildQuoteUrl(quoteRecord.Id);
        Map<Id, User> recipientsById = new Map<Id, User>([
            SELECT Id, Name
            FROM User
            WHERE Id IN :recipientIds
        ]);
        Boolean useInjectedTemplate = Test.isRunningTest()
            && emailTemplateSubjectForTest != null
            && emailTemplateBodyForTest != null;
        List<Messaging.SingleEmailMessage> emails = new List<Messaging.SingleEmailMessage>();
        Id orgWideEmailAddressId = getOrgWideEmailAddressId();

        for (Id recipientId : recipientIds) {
            User recipient = recipientsById.get(recipientId);
            if (recipient == null) {
                continue;
            }

            EmailContent emailContent = useInjectedTemplate
                ? buildEmailContent(recipient, quoteRecord, quoteUrl)
                : null;

            if (useInjectedTemplate) {
                sentEmailCountForTest++;
                recipientIdForTest = recipientId;
                recipientIdsForTest.add(recipientId);
                emailSubjectForTest = emailContent.subject;
                emailBodyForTest = emailContent.plainBody;
                emailHtmlBodyForTest = emailContent.htmlBody;
            }

            Messaging.SingleEmailMessage email = new Messaging.SingleEmailMessage();
            email.setTargetObjectId(recipientId);
            email.setWhatId(quoteRecord.Id);
            email.setSaveAsActivity(false);

            if (useInjectedTemplate) {
                email.setSubject(emailContent.subject);
                email.setPlainTextBody(emailContent.plainBody);
                email.setHtmlBody(emailContent.htmlBody);
            } else {
                email.setTemplateId(getEmailTemplateId());
            }

            if (orgWideEmailAddressId != null) {
                email.setOrgWideEmailAddressId(orgWideEmailAddressId);
            }

            emails.add(email);
        }

        if (!emails.isEmpty()) {
            Messaging.sendEmail(emails);
        }
    }

    private static Set<Id> resolveRecipientIds(Quote quoteRecord) {
        Set<Id> recipientIds = new Set<Id>();
        if (quoteRecord == null) {
            return recipientIds;
        }

        if (quoteRecord.Opportunity != null && quoteRecord.Opportunity.OwnerId != null) {
            recipientIds.add(quoteRecord.Opportunity.OwnerId);
        } else if (quoteRecord.OwnerId != null) {
            recipientIds.add(quoteRecord.OwnerId);
        }

        if (quoteRecord.Account != null && quoteRecord.Account.OwnerId != null) {
            recipientIds.add(quoteRecord.Account.OwnerId);
        } else if (
            quoteRecord.Opportunity != null &&
            quoteRecord.Opportunity.Account != null &&
            quoteRecord.Opportunity.Account.OwnerId != null
        ) {
            recipientIds.add(quoteRecord.Opportunity.Account.OwnerId);
        }

        return recipientIds;
    }

    private static Boolean markStatusForNotification(Id quoteId, String status) {
        String key = String.valueOf(quoteId) + ':' + status;
        if (notifiedStatusKeysForTest.contains(key)) {
            return false;
        }

        notifiedStatusKeysForTest.add(key);
        return true;
    }

    private static Id getEmailTemplateId() {
        List<EmailTemplate> templates = [
            SELECT Id
            FROM EmailTemplate
            WHERE DeveloperName = :EMAIL_TEMPLATE_DEVELOPER_NAME
            LIMIT 1
        ];

        if (templates.isEmpty()) {
            throw new EmailTemplateMissingException('Email template not found: ' + EMAIL_TEMPLATE_DEVELOPER_NAME);
        }

        return templates[0].Id;
    }

    private static Id getOrgWideEmailAddressId() {
        if (orgWideEmailAddressIdForTest != null) {
            return orgWideEmailAddressIdForTest;
        }

        List<OrgWideEmailAddress> addresses = [
            SELECT Id
            FROM OrgWideEmailAddress
            WHERE IsAllowAllProfiles = true
            ORDER BY DisplayName
            LIMIT 1
        ];
        return addresses.isEmpty() ? null : addresses[0].Id;
    }

    private static EmailContent buildEmailContent(User recipient, Quote quoteRecord, String quoteUrl) {
        EmailTemplateSource template = getEmailTemplateSource();
        String subject = mergeTemplate(template.subject, recipient, quoteRecord, quoteUrl);
        String plainBody = mergeTemplate(template.body, recipient, quoteRecord, quoteUrl);
        String htmlBody = plainTextToHtml(plainBody, quoteUrl);
        return new EmailContent(subject, plainBody, htmlBody);
    }

    private static EmailTemplateSource getEmailTemplateSource() {
        if (Test.isRunningTest() && emailTemplateSubjectForTest != null && emailTemplateBodyForTest != null) {
            return new EmailTemplateSource(emailTemplateSubjectForTest, emailTemplateBodyForTest);
        }

        List<EmailTemplate> templates = [
            SELECT Subject, Body
            FROM EmailTemplate
            WHERE DeveloperName = :EMAIL_TEMPLATE_DEVELOPER_NAME
            LIMIT 1
        ];

        if (templates.isEmpty()) {
            throw new EmailTemplateMissingException('Email template not found: ' + EMAIL_TEMPLATE_DEVELOPER_NAME);
        }

        return new EmailTemplateSource(templates[0].Subject, templates[0].Body);
    }

    private static String mergeTemplate(String templateValue, User recipient, Quote quoteRecord, String quoteUrl) {
        String mergedValue = String.isBlank(templateValue) ? '' : templateValue;
        mergedValue = mergedValue.replace('{!User.Name}', safeValue(recipient.Name));
        mergedValue = mergedValue.replace('{!Quote.Id}', safeValue(String.valueOf(quoteRecord.Id)));
        mergedValue = mergedValue.replace('{!Quote.Name}', safeValue(quoteRecord.Name));
        mergedValue = mergedValue.replace('{!Quote.QuoteNumber}', safeValue(quoteRecord.QuoteNumber));
        mergedValue = mergedValue.replace('{!Quote.Status}', safeValue(quoteRecord.Status));
        mergedValue = mergedValue.replace(
            '{!Opportunity.Name}',
            safeValue(quoteRecord.Opportunity == null ? null : quoteRecord.Opportunity.Name)
        );
        mergedValue = mergedValue.replace(
            '{!Opportunity.Rogers_Opp_ID__c}',
            safeValue(quoteRecord.Opportunity == null ? null : quoteRecord.Opportunity.Rogers_Opp_ID__c)
        );
        mergedValue = mergedValue.replace('{!QuoteLink}', safeValue(quoteUrl));
        return mergedValue;
    }

    private static String buildQuoteUrl(Id quoteId) {
        return URL.getOrgDomainUrl().toExternalForm()
            + '/lightning/r/Quote/'
            + EncodingUtil.urlEncode(String.valueOf(quoteId), 'UTF-8')
            + '/view';
    }

    private static String plainTextToHtml(String plainBody, String quoteUrl) {
        String htmlBody = escapeHtml(plainBody).replace('\n', '<br/>');
        String escapedQuoteUrl = escapeHtml(quoteUrl);
        String quoteLink = '<a href="' + escapedQuoteUrl + '">record</a>';
        return htmlBody.replace(escapedQuoteUrl, quoteLink);
    }

    private static String escapeHtml(String value) {
        return String.isBlank(value) ? '' : value.escapeHtml4();
    }

    private static String safeValue(String value) {
        return value == null ? '' : value;
    }

    private class EmailContent {
        String subject;
        String plainBody;
        String htmlBody;

        EmailContent(String subject, String plainBody, String htmlBody) {
            this.subject = subject;
            this.plainBody = plainBody;
            this.htmlBody = htmlBody;
        }
    }

    private class EmailTemplateSource {
        String subject;
        String body;

        EmailTemplateSource(String subject, String body) {
            this.subject = subject;
            this.body = body;
        }
    }

    private class EmailTemplateMissingException extends Exception {}
}