import { LightningElement, api, wire } from 'lwc';
import { getFieldValue, getRecord } from 'lightning/uiRecordApi';
import { refreshApex } from '@salesforce/apex';
import APPROVAL_REASONS_FIELD from '@salesforce/schema/Quote.Approval_Reasons__c';

const FIELDS = [APPROVAL_REASONS_FIELD];
const REFRESH_INTERVAL_MS = 3000;

export default class QuoteApprovalReasonsView extends LightningElement {
    @api recordId;
    groups = [];
    wiredQuoteResult;
    refreshIntervalId;

    connectedCallback() {
        this.refreshIntervalId = window.setInterval(() => {
            if (this.wiredQuoteResult) {
                refreshApex(this.wiredQuoteResult);
            }
        }, REFRESH_INTERVAL_MS);
    }

    disconnectedCallback() {
        if (this.refreshIntervalId) {
            window.clearInterval(this.refreshIntervalId);
            this.refreshIntervalId = undefined;
        }
    }

    @wire(getRecord, { recordId: '$recordId', fields: FIELDS })
    wiredQuote(result) {
        this.wiredQuoteResult = result;
        const { data } = result;
        this.groups = data ? this.parseReasons(getFieldValue(data, APPROVAL_REASONS_FIELD)) : [];
    }

    get hasGroups() {
        return this.groups.length > 0;
    }

    get showEmptyState() {
        return !this.hasGroups;
    }

    parseReasons(value) {
        if (!value) {
            return [];
        }

        const groupsByPersona = new Map();
        value
            .split(/\r?\n/)
            .map((line) => line.trim())
            .filter(Boolean)
            .forEach((line, index) => {
                const parsed = this.parseReasonLine(line);
                const key = `${parsed.sequence}-${parsed.persona}`;

                if (!groupsByPersona.has(key)) {
                    groupsByPersona.set(key, {
                        key,
                        sequence: this.formatDisplaySequence(parsed.sequence),
                        persona: parsed.persona,
                        reasons: []
                    });
                }

                groupsByPersona.get(key).reasons.push({
                    key: `${key}-${index}`,
                    text: parsed.reason
                });
            });

        return Array.from(groupsByPersona.values());
    }

    parseReasonLine(line) {
        const match = line.match(/^(\d+)\.\s+(.+?)\s+-\s+(.+)$/);
        if (!match) {
            return {
                sequence: '',
                persona: 'Approval',
                reason: line
            };
        }

        return {
            sequence: match[1],
            persona: match[2],
            reason: match[3]
        };
    }

    formatDisplaySequence(sequence) {
        if (!sequence) {
            return '';
        }

        const numericSequence = Number(sequence);
        if (Number.isNaN(numericSequence)) {
            return sequence;
        }

        return String(Math.ceil(numericSequence / 10)).padStart(2, '0');
    }
}