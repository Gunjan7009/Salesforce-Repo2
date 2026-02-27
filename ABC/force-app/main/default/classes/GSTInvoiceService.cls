/**
 * @description Service layer for GST Invoice operations.
 * - Maps DTO to sObject
 * - Recomputes tax server-side based on Place of Supply vs Account BillingState
 * - Performs USER_MODE DML with proper validations
 * - Follows DTO + Service separation
 */
public with sharing class GSTInvoiceService {

    public class ValidationException extends Exception {}

    // DTOs
    public class LineItemDTO {
        @AuraEnabled public String productName;
        @AuraEnabled public String hsnCode;
        @AuraEnabled public Decimal quantity;
        @AuraEnabled public Decimal unitPrice;
        // Expected as percentage whole numbers from UI (5, 12, 18, 28); converted server-side to decimal
        @AuraEnabled public Decimal gstRatePercent;
    }

    public class InvoiceDTO {
        @AuraEnabled public Id accountId;
        @AuraEnabled public String invoiceNumber;
        @AuraEnabled public Date invoiceDate;
        @AuraEnabled public String placeOfSupply; // State code/name (string)
        @AuraEnabled public LineItemDTO lineItem;

        // Client-side calculated values (ignored for security; server recomputes)
        @AuraEnabled public Decimal taxableValue;
        @AuraEnabled public Decimal cgst;
        @AuraEnabled public Decimal sgst;
        @AuraEnabled public Decimal igst;
        @AuraEnabled public Decimal totalInvoiceValue;
    }

    /**
     * @description Persists an Invoice__c after recomputing amounts
     * @return Id of created Invoice__c
     */
    public static Id saveInvoice(InvoiceDTO data) {
        validate(data);

        // Load account billing state securely
        Account acc = [
            SELECT Id, BillingState
            FROM Account
            WHERE Id = :data.accountId
            WITH SECURITY_ENFORCED
            LIMIT 1
        ];

        // Compute core values
        Decimal qty   = (data.lineItem.quantity   != null) ? data.lineItem.quantity   : 0;
        Decimal price = (data.lineItem.unitPrice != null) ? data.lineItem.unitPrice : 0;
        // Normalize gstRatePercent to Decimal even if client sends string
        Decimal rateP = 0;
        if (data.lineItem.gstRatePercent != null) {
            // Convert the incoming value to string first, then to Decimal to avoid type-cast issues
            String rateAsString = String.valueOf(data.lineItem.gstRatePercent);
            // Remove any percent symbol just in case (e.g., "18%")
            rateAsString = rateAsString != null ? rateAsString.replace('%',' ').trim() : null;
            if (!String.isBlank(rateAsString)) {
                rateP = Decimal.valueOf(rateAsString);
            }
        }

        // Convert percent to decimal rate (e.g., 18 -> 0.18)
        Decimal rate = (rateP / 100);

        Decimal taxableValue = (qty * price).setScale(2);
        Boolean intra = isIntraState(data.placeOfSupply, acc.BillingState);

        Decimal cgstAmt = 0, sgstAmt = 0, igstAmt = 0;
        if (intra) {
            Decimal halfRate = (rate / 2);
            cgstAmt = (taxableValue * halfRate).setScale(2);
            sgstAmt = (taxableValue * halfRate).setScale(2);
        } else {
            igstAmt = (taxableValue * rate).setScale(2);
        }
        Decimal total = (taxableValue + cgstAmt + sgstAmt + igstAmt).setScale(2);

        Invoice__c inv = new Invoice__c();
        inv.Account__c              = data.accountId;
        // Invoice_Number__c is a numeric field in the org; convert safely from the inbound string
        if (!String.isBlank(data.invoiceNumber)) {
            try {
                inv.Invoice_Number__c = Decimal.valueOf(data.invoiceNumber);
            } catch (Exception e) {
                throw new ValidationException('Invoice Number must be numeric.');
            }
        }
        inv.Invoice_Date__c         = data.invoiceDate;
        inv.Place_of_Supply__c      = data.placeOfSupply;
        inv.Taxable_Value__c        = taxableValue;
        inv.CGST__c                 = cgstAmt;
        inv.SGST__c                 = sgstAmt;
        inv.IGST__c                 = igstAmt;
        inv.Total_Invoice_Value__c  = total;

        // Perform USER_MODE DML per General Salesforce Development Requirements
        Database.SaveResult sr = Database.insert(inv, AccessLevel.USER_MODE);
        if (!sr.isSuccess()) {
            String msg = 'Failed to save invoice.';
            if (sr.getErrors() != null && !sr.getErrors().isEmpty()) {
                msg = sr.getErrors()[0].getMessage();
            }
            throw new ValidationException(msg);
        }
        return sr.getId();
    }

    private static Boolean isIntraState(String placeOfSupply, String billingState) {
        if (String.isBlank(placeOfSupply) || String.isBlank(billingState)) {
            return false;
        }
        // Normalize for comparison - support codes like 'TN' as well as full names
        String pos = placeOfSupply.trim().toLowerCase();
        String bs  = billingState.trim().toLowerCase();
        return pos == bs;
    }

    private static void validate(InvoiceDTO data) {
        if (data == null) {
            throw new ValidationException('Request payload is required.');
        }
        if (data.accountId == null) {
            throw new ValidationException('Account is required.');
        }
        if (String.isBlank(data.invoiceNumber)) {
            throw new ValidationException('Invoice Number is required.');
        }
        if (data.invoiceDate == null) {
            throw new ValidationException('Invoice Date is required.');
        }
        if (String.isBlank(data.placeOfSupply)) {
            throw new ValidationException('Place of Supply is required.');
        }
        if (data.lineItem == null) {
            throw new ValidationException('Line item is required.');
        }
        if (data.lineItem.quantity == null || data.lineItem.quantity <= 0) {
            throw new ValidationException('Quantity must be greater than 0.');
        }
        if (data.lineItem.unitPrice == null || data.lineItem.unitPrice < 0) {
            throw new ValidationException('Unit Price must be zero or positive.');
        }
        if (data.lineItem.gstRatePercent == null || data.lineItem.gstRatePercent < 0) {
            throw new ValidationException('GST Rate is required.');
        }
    }
}
