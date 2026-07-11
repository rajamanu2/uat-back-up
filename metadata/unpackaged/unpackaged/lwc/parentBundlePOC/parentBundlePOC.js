import { LightningElement, api, track } from 'lwc';
import getBundleProducts from '@salesforce/apex/BundleProductController.getBundleProducts';
import getChildProducts from '@salesforce/apex/BundleProductController.getChildProducts';
import createQuoteLineItems from '@salesforce/apex/BundleProductController.createQuoteLineItems';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';

export default class BundleSelector extends LightningElement {

    @api recordId;
    @track bundles = [];

    connectedCallback() {
        this.loadBundles();
    }

    loadBundles() {
        getBundleProducts()
            .then(result => {
                this.bundles = result.map(b => ({
                    ...b,
                    children: []
                }));

                this.bundles.forEach(bundle => {
                    getChildProducts({ bundleId: bundle.Id })
                        .then(res => {
                            bundle.children = res.map(c => ({
                                ...c,
                                quantity: 0,
                                isSelected: false,
                                disabled: true,
                                price: 0
                            }));
                            this.bundles = [...this.bundles];
                        });
                });
            })
            .catch(error => console.error(error));
    }

    handleCheck(event) {
        const id = event.target.dataset.id;
        const checked = event.target.checked;

        // Better reactivity mapping
        this.bundles = this.bundles.map(b => {
            const updatedChildren = b.children.map(c => {
                if (c.Id === id) {
                    return {
                        ...c,
                        isSelected: checked,
                        disabled: !checked,
                        quantity: checked ? c.quantity : 0 // reset qty if unchecked
                    };
                }
                return c;
            });
            return { ...b, children: updatedChildren };
        });
    }

    handleQty(event) {
        const id = event.target.dataset.id;
        // Fallback to 0 if the user blanks out the input
        const qty = parseInt(event.target.value, 10) || 0;

        this.bundles = this.bundles.map(b => {
            const updatedChildren = b.children.map(c => {
                if (c.Id === id) {
                    return { ...c, quantity: qty };
                }
                return c;
            });
            return { ...b, children: updatedChildren };
        });
    }

    handleInsert() {
        let items = [];

        this.bundles.forEach(b => {
            b.children.forEach(c => {
                if (c.isSelected && c.quantity > 0) {
                    items.push({
                        productId: c.Id,
                        quantity: c.quantity
                    });
                }
            });
        });

        if (items.length === 0) {
            this.showToast('Error', 'Select product and enter a quantity greater than 0', 'error');
            return;
        }

        createQuoteLineItems({
            quoteId: this.recordId,
            items: items // No need to JSON.stringify/parse anymore!
        })
        .then(() => {
            this.showToast('Success', 'Quote Line Items Created Successfully', 'success');
            // Optional: You can call this.loadBundles() here to refresh the UI
        })
        .catch(error => {
            console.error('Insert error:', error);
            const msg = error.body ? error.body.message : error.message;
            this.showToast('Error', msg, 'error');
        });
    }

    showToast(title, message, variant) {
        this.dispatchEvent(
            new ShowToastEvent({ title, message, variant })
        );
    }
}