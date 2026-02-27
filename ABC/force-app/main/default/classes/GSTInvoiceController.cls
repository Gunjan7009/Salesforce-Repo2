/**
 * @description Controller class exposing AuraEnabled methods for GST Invoice operations.
 * Follows with sharing, user-mode DML via service, and DTO pattern.
 */
public with sharing class GSTInvoiceController {
    public class AccountInfoDTO {
        @AuraEnabled public String name;
        @AuraEnabled public String billingState;
        @AuraEnabled public String gstin;
    }

    /**
     * @description Returns billing state and GSTIN for the given account
     */
    @AuraEnabled(cacheable=true)
    public static AccountInfoDTO getAccountDetails(Id accountId) {
        if (accountId == null) {
            throw new AuraHandledException('Account Id is required');
        }
        AccountInfoDTO dto = new AccountInfoDTO();
        Account acc = [
            SELECT Name, BillingState, GSTIN__c
            FROM Account
            WHERE Id = :accountId
            WITH SECURITY_ENFORCED
            LIMIT 1
        ];
        dto.name = acc.Name;
        dto.billingState = acc.BillingState;
        dto.gstin = acc.GSTIN__c;
        return dto;
    }

    /**
     * @description Saves an invoice record using the service. Performs server-side recompute for safety.
     */
    @AuraEnabled
    public static Id saveInvoice(GSTInvoiceService.InvoiceDTO data) {
        try {
            return GSTInvoiceService.saveInvoice(data);
        } catch (GSTInvoiceService.ValidationException vex) {
            throw new AuraHandledException(vex.getMessage());
        } catch (Exception ex) {
            // Generic safe message; details can be logged if needed
            throw new AuraHandledException('An unexpected error occurred while saving the invoice.');
        }
    }
}
