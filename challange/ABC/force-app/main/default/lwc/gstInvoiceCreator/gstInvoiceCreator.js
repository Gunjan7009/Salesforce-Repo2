import { LightningElement, track } from 'lwc';
import getAccountDetails from '@salesforce/apex/GSTInvoiceController.getAccountDetails';
import saveInvoice from '@salesforce/apex/GSTInvoiceController.saveInvoice';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';

export default class GstInvoiceCreator extends LightningElement {
    @track accountId;
    @track accountDetails = {}; // init to empty object to avoid null dereference

    // Header
    // Invoice number must be numeric because the Apex field is Decimal
    @track invoiceNumber = `${new Date().getTime()}`;
    @track invoiceDate = new Date().toISOString().slice(0, 10); // yyyy-MM-dd
    @track placeOfSupply = '';

    // Line item (single)
    @track lineItem = {
        productName: '',
        hsnCode: '',
        quantity: null,
        unitPrice: null,
        gstRatePercent: null // 5, 12, 18, 28
    };

    // Calculated
    @track taxableValue = 0;
    @track cgst = 0;
    @track sgst = 0;
    @track igst = 0;
    @track totalInvoiceValue = 0;

    // Picklists
    get stateOptions() {
        // Common Indian state codes (extend as needed)
        return [
            { label: 'TN - Tamil Nadu', value: 'TN' },
            { label: 'KA - Karnataka', value: 'KA' },
            { label: 'MH - Maharashtra', value: 'MH' },
            { label: 'MP - Madhya Pradesh', value: 'MP' },
            { label: 'DL - Delhi', value: 'DL' },
            { label: 'GJ - Gujarat', value: 'GJ' },
            { label: 'RJ - Rajasthan', value: 'RJ' },
            { label: 'KL - Kerala', value: 'KL' },
            { label: 'WB - West Bengal', value: 'WB' },
            { label: 'UP - Uttar Pradesh', value: 'UP' },
            { label: 'AP - Andhra Pradesh', value: 'AP' }
        ];
    }

    get gstRateOptions() {
        return [
            { label: '5%', value: 5 },
            { label: '12%', value: 12 },
            { label: '18%', value: 18 },
            { label: '28%', value: 28 }
        ];
    }

    get isSaveDisabled() {
        return !(
            this.accountId &&
            this.invoiceNumber &&
            this.invoiceDate &&
            this.placeOfSupply &&
            this.lineItem.quantity > 0 &&
            this.lineItem.unitPrice >= 0 &&
            this.lineItem.gstRatePercent >= 0
        );
    }

    // Account selection from lightning-input-field
    async handleAccountChange(event) {
        // For lightning-input-field, the value is in event.target.value
        const value = event.target.value;
        // Ensure we have a valid ID string (15-18 characters)
        if (value && typeof value === 'string' && /^[a-zA-Z0-9]{15,18}$/.test(value)) {
            this.accountId = value;
        } else {
            this.accountId = null;
        }

        if (!this.accountId) {
            this.accountDetails = {};
            this.recalculate();
            return;
        }
        try {
            const dto = await getAccountDetails({ accountId: this.accountId });
            // Safely map returned values; controller returns { billingState, gstin }
            this.accountDetails = {
                name: '', // LDS input-field shows the name
                gstin: dto && dto.gstin ? dto.gstin : '',
                billingState: dto && dto.billingState ? dto.billingState : ''
            };
            this.recalculate();
        } catch (e) {
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Error',
                    message: this._msg(e) || 'Failed to fetch account details.',
                    variant: 'error'
                })
            );
            this.accountDetails = {};
        }
    }

    handleHeaderChange(event) {
        const { name, value } = event.target;
        if (name === 'invoiceNumber') {
            // Only allow numeric values; Apex expects Decimal
            const numeric = value && value.trim();
            if (numeric && !/^[0-9]+$/.test(numeric)) {
                this.dispatchEvent(
                    new ShowToastEvent({
                        title: 'Invalid Invoice Number',
                        message: 'Invoice Number must be numeric.',
                        variant: 'error'
                    })
                );
                return;
            }
            this.invoiceNumber = numeric;
        } else if (name === 'invoiceDate') {
            this.invoiceDate = value;
        } else if (name === 'placeOfSupply') {
            this.placeOfSupply = value;
        }
        this.recalculate();
    }

    handleLineChange(event) {
        const { name, value } = event.target;
        if (name === 'productName') {
            this.lineItem.productName = value;
        } else if (name === 'hsnCode') {
            this.lineItem.hsnCode = value;
        } else if (name === 'quantity') {
            this.lineItem.quantity = value ? parseFloat(value) : null;
        } else if (name === 'unitPrice') {
            this.lineItem.unitPrice = value ? parseFloat(value) : null;
        } else if (name === 'gstRatePercent') {
            // lightning-combobox returns string; convert to number
            this.lineItem.gstRatePercent = value ? parseFloat(value) : null;
        }
        this.recalculate();
    }

    recalculate() {
        const qty = this.lineItem.quantity || 0;
        const price = this.lineItem.unitPrice || 0;
        const ratePercent = this.lineItem.gstRatePercent || 0;
        const rate = ratePercent / 100.0;

        const taxable = this._round(qty * price);
        let cgst = 0, sgst = 0, igst = 0;

        const billingState = this.accountDetails && this.accountDetails.billingState
            ? String(this.accountDetails.billingState).trim().toLowerCase()
            : '';
        const pos = this.placeOfSupply ? String(this.placeOfSupply).trim().toLowerCase() : '';

        const intra = billingState && pos && billingState === pos;

        if (intra) {
            const half = rate / 2.0;
            cgst = this._round(taxable * half);
            sgst = this._round(taxable * half);
            igst = 0;
        } else {
            igst = this._round(taxable * rate);
            cgst = 0;
            sgst = 0;
        }
        const total = this._round(taxable + cgst + sgst + igst);

        this.taxableValue = taxable;
        this.cgst = cgst;
        this.sgst = sgst;
        this.igst = igst;
        this.totalInvoiceValue = total;
    }

    async handleSave() {
        try {
            if (!this.accountId) {
                this.dispatchEvent(
                    new ShowToastEvent({
                        title: 'Missing Account',
                        message: 'Please select an Account before saving.',
                        variant: 'error'
                    })
                );
                return;
            }
            const payload = {
                accountId: this.accountId,
                invoiceNumber: this.invoiceNumber,
                invoiceDate: this.invoiceDate, // ISO yyyy-MM-dd -> Apex Date
                placeOfSupply: this.placeOfSupply,
                lineItem: {
                    productName: this.lineItem.productName,
                    hsnCode: this.lineItem.hsnCode,
                    quantity: this.lineItem.quantity,
                    unitPrice: this.lineItem.unitPrice,
                    gstRatePercent: this.lineItem.gstRatePercent
                },
                taxableValue: this.taxableValue,
                cgst: this.cgst,
                sgst: this.sgst,
                igst: this.igst,
                totalInvoiceValue: this.totalInvoiceValue
            };
            const newId = await saveInvoice({ data: payload });
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Invoice Created',
                    message: `Invoice created successfully. Id: ${newId}`,
                    variant: 'success'
                })
            );
            // Optionally reset form or keep values
        } catch (e) {
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Save Failed',
                    message: this._msg(e) || 'An unexpected error occurred while saving.',
                    variant: 'error'
                })
            );
        }
    }

    _round(val) {
        // round to 2 decimals
        return Math.round((val + Number.EPSILON) * 100) / 100;
    }

    _msg(e) {
        return (e && (e.body && e.body.message)) ? e.body.message : (e && e.message) ? e.message : null;
    }

    _normalizeId(val) {
        if (!val) {
            return null;
        }
        const v = Array.isArray(val) ? val[0] : val;
        // Basic 15/18-char SFID check
        const isId = /^[a-zA-Z0-9]{15,18}$/.test(v);
        return isId ? v : null;
    }
}
