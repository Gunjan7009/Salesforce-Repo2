import { LightningElement, track, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import searchAccount from '@salesforce/apex/CustomerOnboardingController.searchAccount';
import onboardCustomer from '@salesforce/apex/CustomerOnboardingController.onboardCustomer';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';

const GSTIN_REGEX = /^([0-9]{2}[A-Z]{5}[0-9]{4}[A-Z]{1}[1-9A-Z]{1}Z[0-9A-Z]{1})+$/;

export default class GstinOnboarding extends NavigationMixin(LightningElement) {
    // Flow/configurable input
    @api preFilledGstin;

    // Search view state
    @track isSearchView = true;
    @track isWizardView = false;
    @track gstin = '';
    @track result = undefined;
    @track showCreateButton = false;
    @track errorText = '';
    isLoading = false;

    // Wizard state
    @track currentStep = '1';
    @track hasWizardError = false;
    @track wizardError = '';
    @track shippingSame = true;

    @track acc = {
        Name: '',
        GSTIN__c: '',
        PAN__c: '',
        Business_Type__c: '',
        MSME_Number__c: '',
        Annual_Turnover__c: null,
        Industry: '',
        BillingStreet: '',
        BillingCity: '',
        BillingState: '',
        BillingPostalCode: '',
        ShippingStreet: '',
        ShippingCity: '',
        ShippingState: '',
        ShippingPostalCode: ''
    };

    @track con = {
        LastName: '',
        Phone: '',
        Email: '',
        Title: ''
    };

    // Derived display-only state
    @track derivedState = '';
    get isSearchDisabled() {
        return !this.gstin || this.gstin.length !== 15;
    }
    get hasResult() {
        return !!this.result;
    }

    // Wizard helpers
    get isStep1() {
        return this.currentStep === '1';
    }
    get isStep2() {
        return this.currentStep === '2';
    }
    get isStep3() {
        return this.currentStep === '3';
    }
    get isBackDisabled() {
        return this.currentStep === '1';
    }
    get isNextDisabled() {
        if (this.currentStep === '1') {
            return !(this.acc.Name && this.acc.GSTIN__c && this.acc.GSTIN__c.length === 15 && GSTIN_REGEX.test(this.acc.GSTIN__c));
        }
        if (this.currentStep === '2') {
            return !(this.acc.BillingCity && this.acc.BillingState);
        }
        return false;
    }
    get isFinishDisabled() {
        if (this.currentStep !== '3') return true;
        return !(this.con.LastName);
    }

    // Search view handlers
    handleGstinChange(event) {
        this.gstin = event.target.value ? event.target.value.toUpperCase() : '';
    }
    handleGstinBlur() {
        if (!this.gstin) return;
        const val = this.gstin.toUpperCase();
        this.gstin = val;
        if (!GSTIN_REGEX.test(val)) {
            this.errorText = 'Invalid GSTIN format.';
            this.result = undefined;
            this.showCreateButton = false;
            return;
        }
        this.errorText = '';
    }

    async handleSearch() {
        this.errorText = '';
        this.result = undefined;
        this.showCreateButton = false;

        const val = (this.gstin || '').toUpperCase();
        if (!GSTIN_REGEX.test(val)) {
            this.errorText = 'Invalid GSTIN format.';
            return;
        }

        this.isLoading = true;
        try {
            const resp = await searchAccount({ gstin: val });
            if (resp && resp.length > 0) {
                this.result = resp[0];
                this.showCreateButton = false;
            } else {
                this.result = undefined;
                this.showCreateButton = true;
            }
        } catch (e) {
            this.errorText = this.parseError(e);
        } finally {
            this.isLoading = false;
        }
    }

    openAccount() {
        if (!this.result || !this.result.accountId) return;
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: {
                recordId: this.result.accountId,
                objectApiName: 'Account',
                actionName: 'view'
            }
        });
    }

    connectedCallback() {
        // If LWC is placed on a Flow Screen or configured with a default GSTIN, prefill and validate
        if (this.preFilledGstin) {
            this.gstin = (this.preFilledGstin || '').toUpperCase();
            if (GSTIN_REGEX.test(this.gstin)) {
                // Optionally auto-trigger search; keep UX conservative and do not auto-call server
                // this.handleSearch();
            }
        }
    }

    switchToWizard = () => {
        this.isSearchView = false;
        this.isWizardView = true;
        // Carry GSTIN from search into wizard
        if (this.gstin) {
            this.acc.GSTIN__c = this.gstin.toUpperCase();
            this.deriveFromGstin(this.acc.GSTIN__c);
        }
        this.currentStep = '1';
        this.wizardError = '';
        this.hasWizardError = false;
    };

    cancelWizard = () => {
        // Reset wizard state and go back to search
        this.isWizardView = false;
        this.isSearchView = true;
        this.currentStep = '1';
        this.wizardError = '';
        this.hasWizardError = false;
        // keep search GSTIN and results as-is
    };

    // Wizard Step 1 handlers
    handleAccChange = (event) => {
        const field = event.target.dataset.field;
        this.acc = { ...this.acc, [field]: event.target.type === 'number' ? Number(event.target.value) : event.target.value };
    };

    handleGstinInWizard = (event) => {
        const val = (event.target.value || '').toUpperCase();
        this.acc = { ...this.acc, GSTIN__c: val };
        this.deriveFromGstin(val);
    };

    deriveFromGstin(val) {
        this.derivedState = '';
        // Auto-fill PAN from chars 3-12; index base 1 => substring(2,12) JS uses 0-based end-exclusive
        if (val && val.length >= 12) {
            const pan = val.substring(2, 12);
            this.acc = { ...this.acc, PAN__c: pan };
        }
        // Extract first 2 chars for state code and prefill BillingState at step 2
        if (val && val.length >= 2) {
            const stateCode = val.substring(0, 2);
            // Keep display for step 1; set BillingState only if empty to avoid overwriting user changes later
            this.derivedState = stateCode;
            if (!this.acc.BillingState) {
                this.acc = { ...this.acc, BillingState: stateCode };
            }
        }
    }

    // Step 2
    handleShippingSame = (event) => {
        this.shippingSame = event.target.checked;
        if (this.shippingSame) {
            this.acc = {
                ...this.acc,
                ShippingStreet: this.acc.BillingStreet,
                ShippingCity: this.acc.BillingCity,
                ShippingState: this.acc.BillingState,
                ShippingPostalCode: this.acc.BillingPostalCode
            };
        }
    };

    // Step 3
    handleConChange = (event) => {
        const field = event.target.dataset.field;
        this.con = { ...this.con, [field]: event.target.value };
    };

    // Navigation
    nextStep = () => {
        if (this.currentStep === '1') {
            // validate GSTIN format at move to step2
            const g = (this.acc.GSTIN__c || '').toUpperCase();
            if (!GSTIN_REGEX.test(g)) {
                this.setWizardError('Invalid GSTIN format.');
                return;
            }
            this.clearWizardError();
            this.currentStep = '2';
        } else if (this.currentStep === '2') {
            this.clearWizardError();
            this.currentStep = '3';
        }
    };

    prevStep = () => {
        if (this.currentStep === '2') {
            this.currentStep = '1';
        } else if (this.currentStep === '3') {
            this.currentStep = '2';
        }
    };

    async finish() {
        this.clearWizardError();
        // Minimal validation
        if (!this.acc.Name) return this.setWizardError('Account Name is required.');
        const g = (this.acc.GSTIN__c || '').toUpperCase();
        if (!GSTIN_REGEX.test(g)) return this.setWizardError('Invalid GSTIN format.');
        if (!this.con.LastName) return this.setWizardError('Contact Last Name is required.');

        // Normalize values
        const accToSend = { ...this.acc, GSTIN__c: g };
        const conToSend = { ...this.con };

        try {
            const accountId = await onboardCustomer({ acc: accToSend, con: conToSend });
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Success',
                    message: 'Customer onboarded successfully.',
                    variant: 'success'
                })
            );
            // Navigate to new Account
            this[NavigationMixin.Navigate]({
                type: 'standard__recordPage',
                attributes: {
                    recordId: accountId,
                    objectApiName: 'Account',
                    actionName: 'view'
                }
            });
            // Reset wizard and go back to search view
            this.cancelWizard();
            // Optionally set the result to the newly created account summary (not fetched here)
        } catch (e) {
            this.setWizardError(this.parseError(e));
        }
    }

    // Utils
    setWizardError(msg) {
        this.hasWizardError = true;
        this.wizardError = msg;
    }
    clearWizardError() {
        this.hasWizardError = false;
        this.wizardError = '';
    }
    parseError(e) {
        if (!e) return 'Unexpected error';
        if (e.body && e.body.message) return e.body.message;
        if (Array.isArray(e.body) && e.body.length && e.body[0].message) return e.body[0].message;
        if (e.message) return e.message;
        return 'Unexpected error';
    }
}
