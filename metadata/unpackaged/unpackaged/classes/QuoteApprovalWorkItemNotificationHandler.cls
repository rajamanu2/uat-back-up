public without sharing class QuoteApprovalWorkItemNotificationHandler {
    private static final String NOTIFICATION_TYPE_API_NAME = 'Quote_Approval_Assigned';
    private static final String EMAIL_TEMPLATE_DEVELOPER_NAME = 'Quote_Approval_Assigned_Detail';

    @TestVisible
    private static Id notificationTypeIdForTest;
    @TestVisible
    private static Boolean skipNotificationTypeForTest = false;
    @TestVisible
    private static Integer sentNotificationCountForTest = 0;
    @TestVisible
    private static Integer failedNotificationCountForTest = 0;
    @TestVisible
    private static Integer sentEmailCountForTest = 0;
    @TestVisible
    private static Integer failedEmailCountForTest = 0;
    @TestVisible
    private static String targetPageRefForTest;
    @TestVisible
    private static String notificationTitleForTest;
    @TestVisible
    private static String notificationBodyForTest;
    @TestVisible
    private static String emailSubjectForTest;
    @TestVisible
    private static String emailBodyForTest;
    @TestVisible
    private static String emailHtmlBodyForTest;
    @TestVisible
    private static Id orgWideEmailAddressIdForTest;
    @TestVisible
    private static String emailTemplateSubjectForTest;
    @TestVisible
    private static String emailTemplateBodyForTest;

    public static void notifyAssignedApprover(Id recipientId, Id quoteId) {
        if (recipientId == null || quoteId == null) {
            return;
        }

        List<Quote> quotes = [
            SELECT Id, Name, QuoteNumber, Opportunity.Name, Opportunity.Rogers_Opp_ID__c
            FROM Quote
            WHERE Id = :quoteId
            LIMIT 1
        ];

        if (quotes.isEmpty()) {
            return;
        }

        Id notificationTypeId = getNotificationTypeId();
        if (notificationTypeId != null) {
            sendNotificationSafely(notificationTypeId, recipientId, quotes[0]);
        }
        sendEmailSafely(recipientId, quotes[0]);
    }

    public static void notifyQuoteOwnerRejected(Id quoteId) {
        if (quoteId == null) {
            return;
        }

        Id notificationTypeId = getNotificationTypeId();
        if (notificationTypeId == null) {
            return;
        }

        List<Quote> quotes = [
            SELECT Id, Name, QuoteNumber, OwnerId
            FROM Quote
            WHERE Id = :quoteId
            LIMIT 1
        ];

        if (quotes.isEmpty() || quotes[0].OwnerId == null) {
            return;
        }

        sendRejectedNotificationSafely(notificationTypeId, quotes[0]);
        QuoteApprovalOppOwnerEmailHandler.notifyCurrentStatus(quoteId);
    }

    private static Id getNotificationTypeId() {
        if (Test.isRunningTest() && skipNotificationTypeForTest == true) {
            return null;
        }
        if (notificationTypeIdForTest != null) {
            return notificationTypeIdForTest;
        }

        List<CustomNotificationType> notificationTypes = [
            SELECT Id
            FROM CustomNotificationType
            WHERE CustomNotifTypeName = :NOTIFICATION_TYPE_API_NAME
            LIMIT 1
        ];
        return notificationTypes.isEmpty() ? null : notificationTypes[0].Id;
    }

    private static void sendNotificationSafely(Id notificationTypeId, Id recipientId, Quote quoteRecord) {
        try {
            sendNotification(notificationTypeId, recipientId, quoteRecord);
        } catch (Exception error) {
            if (Test.isRunningTest()) {
                failedNotificationCountForTest++;
            }
            System.debug(LoggingLevel.WARN, 'Quote approval custom notification failed: ' + error.getMessage());
        }
    }

    private static void sendNotification(Id notificationTypeId, Id recipientId, Quote quoteRecord) {
        Messaging.CustomNotification notification = new Messaging.CustomNotification();
        notification.setNotificationTypeId(notificationTypeId);
        String targetPageRef = buildQuoteTargetPageRef(quoteRecord.Id);
        notification.setTargetPageRef(targetPageRef);
        sendNotification(
            notification,
            recipientId,
            targetPageRef,
            'Quote approval assigned',
            'Approval is assigned to you for quote ' + quoteRecord.Name + '.'
        );
    }

    private static void sendRejectedNotificationSafely(Id notificationTypeId, Quote quoteRecord) {
        try {
            sendRejectedNotification(notificationTypeId, quoteRecord);
        } catch (Exception error) {
            if (Test.isRunningTest()) {
                failedNotificationCountForTest++;
            }
            System.debug(LoggingLevel.WARN, 'Quote rejection custom notification failed: ' + error.getMessage());
        }
    }

    private static void sendRejectedNotification(Id notificationTypeId, Quote quoteRecord) {
        Messaging.CustomNotification notification = new Messaging.CustomNotification();
        notification.setNotificationTypeId(notificationTypeId);
        String targetPageRef = buildQuoteTargetPageRef(quoteRecord.Id);
        notification.setTargetPageRef(targetPageRef);
        String quoteNumber = String.isBlank(quoteRecord.QuoteNumber) ? quoteRecord.Name : quoteRecord.QuoteNumber;
        sendNotification(
            notification,
            quoteRecord.OwnerId,
            targetPageRef,
            'Quote rejected',
            quoteNumber + ' - This quote has been rejected'
        );
    }

    private static void sendNotification(
        Messaging.CustomNotification notification,
        Id recipientId,
        String targetPageRef,
        String title,
        String body
    ) {
        notification.setTitle(title);
        notification.setBody(body);

        if (Test.isRunningTest()) {
            targetPageRefForTest = targetPageRef;
            notificationTitleForTest = title;
            notificationBodyForTest = body;
            sentNotificationCountForTest++;
            return;
        }

        notification.send(new Set<String>{ String.valueOf(recipientId) });
    }

    private static void sendEmailSafely(Id recipientId, Quote quoteRecord) {
        try {
            sendEmail(recipientId, quoteRecord);
        } catch (Exception error) {
            if (Test.isRunningTest()) {
                failedEmailCountForTest++;
            }
            System.debug(LoggingLevel.WARN, 'Quote approval email notification failed: ' + error.getMessage());
        }
    }

    private static void sendEmail(Id recipientId, Quote quoteRecord) {
        String quoteUrl = buildQuoteApprovalUrl(quoteRecord.Id);
        User recipient = [
            SELECT Id, Name
            FROM User
            WHERE Id = :recipientId
            LIMIT 1
        ];
        Boolean useInjectedTemplate = Test.isRunningTest()
            && emailTemplateSubjectForTest != null
            && emailTemplateBodyForTest != null;
        EmailContent emailContent = useInjectedTemplate
            ? buildEmailContent(recipient, quoteRecord, quoteUrl)
            : null;

        if (useInjectedTemplate) {
            sentEmailCountForTest++;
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

        Id orgWideEmailAddressId = getOrgWideEmailAddressId();
        if (orgWideEmailAddressId != null) {
            email.setOrgWideEmailAddressId(orgWideEmailAddressId);
        }

        Messaging.sendEmail(new Messaging.SingleEmailMessage[]{ email });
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
        mergedValue = mergedValue.replace(
            '{!Opportunity.Name}',
            safeValue(quoteRecord.Opportunity == null ? null : quoteRecord.Opportunity.Name)
        );
        mergedValue = mergedValue.replace(
            '{!Opportunity.Rogers_Opp_ID__c}',
            safeValue(quoteRecord.Opportunity == null ? null : quoteRecord.Opportunity.Rogers_Opp_ID__c)
        );
        mergedValue = mergedValue.replace('{!ApprovalLink}', safeValue(quoteUrl));
        return mergedValue;
    }

    private static String buildQuoteTargetPageRef(Id quoteId) {
        return JSON.serialize(new Map<String, Object>{
            'type' => 'standard__component',
            'attributes' => new Map<String, Object>{
                'componentName' => 'c__quoteApprovalHistory'
            },
            'state' => new Map<String, Object>{
                'c__recordId' => String.valueOf(quoteId)
            }
        });
    }

    private static String buildQuoteApprovalUrl(Id quoteId) {
        String encodedQuoteId = EncodingUtil.urlEncode(String.valueOf(quoteId), 'UTF-8');
        return URL.getOrgDomainUrl().toExternalForm()
            + '/lightning/cmp/c__quoteApprovalHistory?c__recordId='
            + encodedQuoteId;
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