@IsTest
private class GSTInvoiceTest {

    // Generic mock to satisfy any HTTP callouts invoked during tests
    private class StubCalloutMock implements HttpCalloutMock {
        public HTTPResponse respond(HTTPRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{}');
            return res;
        }
    }

    @TestSetup
    static void setupData() {
        // Set up mock for any HTTP callouts that might be triggered by triggers/automations
        Test.setMock(HttpCalloutMock.class, new StubCalloutMock());
        
        // Create an Account with BillingState = 'TN' and GSTIN__c
        Account acc = new Account(Name = 'Test Customer TN', BillingState = 'TN', GSTIN__c = '33ABCDE1234F1Z5');
        insert acc;
    }

    private static Account getAccount() {
        return [SELECT Id, BillingState FROM Account WHERE Name = 'Test Customer TN' LIMIT 1];
    }

    @IsTest
    static void testIntraState_CGST_SGST() {
        Account acc = getAccount();

        GSTInvoiceService.InvoiceDTO dto = new GSTInvoiceService.InvoiceDTO();
        dto.accountId = acc.Id;
        dto.invoiceNumber = '1001';
        dto.invoiceDate = Date.today();
        dto.placeOfSupply = 'TN'; // matches BillingState 'TN' -> intra-state

        GSTInvoiceService.LineItemDTO li = new GSTInvoiceService.LineItemDTO();
        li.productName = 'Prod A';
        li.hsnCode = '1234';
        li.quantity = 10;
        li.unitPrice = 100;
        li.gstRatePercent = 18; // 18%

        dto.lineItem = li;

        Test.setMock(HttpCalloutMock.class, new StubCalloutMock());
        Test.startTest();
        Id invId = GSTInvoiceService.saveInvoice(dto);
        Test.stopTest();

        System.assertNotEquals(null, invId, 'Invoice should be created');
        Invoice__c inv = [SELECT Taxable_Value__c, CGST__c, SGST__c, IGST__c, Total_Invoice_Value__c, Place_of_Supply__c
                          FROM Invoice__c WHERE Id = :invId];

        // Taxable = 1000
        System.assertEquals(1000, inv.Taxable_Value__c.setScale(0), 'Taxable mismatch');
        // For 18%, intra -> CGST=9%, SGST=9% -> 90 each
        System.assertEquals(90, inv.CGST__c.setScale(0), 'CGST mismatch for intra-state');
        System.assertEquals(90, inv.SGST__c.setScale(0), 'SGST mismatch for intra-state');
        System.assertEquals(0, inv.IGST__c.setScale(0), 'IGST should be zero for intra-state');
        System.assertEquals(1180, inv.Total_Invoice_Value__c.setScale(0), 'Total mismatch for intra-state');
        System.assertEquals('TN', inv.Place_of_Supply__c, 'POS should be TN');
    }

    @IsTest
    static void testInterState_IGST() {
        Account acc = getAccount();

        GSTInvoiceService.InvoiceDTO dto = new GSTInvoiceService.InvoiceDTO();
        dto.accountId = acc.Id;
        dto.invoiceNumber = '1002';
        dto.invoiceDate = Date.today();
        dto.placeOfSupply = 'KA'; // different from BillingState 'TN' -> inter-state

        GSTInvoiceService.LineItemDTO li = new GSTInvoiceService.LineItemDTO();
        li.productName = 'Prod B';
        li.hsnCode = '5678';
        li.quantity = 5;
        li.unitPrice = 200;
        li.gstRatePercent = 12; // 12%

        dto.lineItem = li;

        Test.setMock(HttpCalloutMock.class, new StubCalloutMock());
        Test.startTest();
        Id invId = GSTInvoiceService.saveInvoice(dto);
        Test.stopTest();

        System.assertNotEquals(null, invId, 'Invoice should be created');
        Invoice__c inv = [SELECT Taxable_Value__c, CGST__c, SGST__c, IGST__c, Total_Invoice_Value__c
                          FROM Invoice__c WHERE Id = :invId];

        // Taxable = 1000
        System.assertEquals(1000, inv.Taxable_Value__c.setScale(0), 'Taxable mismatch');
        // Inter -> IGST = 12% of 1000 = 120
        System.assertEquals(0, inv.CGST__c.setScale(0), 'CGST should be zero for inter-state');
        System.assertEquals(0, inv.SGST__c.setScale(0), 'SGST should be zero for inter-state');
        System.assertEquals(120, inv.IGST__c.setScale(0), 'IGST mismatch for inter-state');
        System.assertEquals(1120, inv.Total_Invoice_Value__c.setScale(0), 'Total mismatch for inter-state');
    }

    @IsTest
    static void testValidationAndBulk() {
        Account acc = getAccount();

        // 1) Expect validation on missing Account
        GSTInvoiceService.InvoiceDTO invalidDto1 = new GSTInvoiceService.InvoiceDTO();
        invalidDto1.accountId = null;
        invalidDto1.invoiceNumber = '9999';
        invalidDto1.invoiceDate = Date.today();
        invalidDto1.placeOfSupply = 'TN';
        GSTInvoiceService.LineItemDTO line = new GSTInvoiceService.LineItemDTO();
        line.quantity = 1; line.unitPrice = 10; line.gstRatePercent = 5;
        invalidDto1.lineItem = line;

        try {
            Test.setMock(HttpCalloutMock.class, new StubCalloutMock());
            Test.startTest();
            GSTInvoiceService.saveInvoice(invalidDto1);
            Test.stopTest();
            System.assert(false, 'Expected ValidationException for missing Account');
        } catch (GSTInvoiceService.ValidationException ex) {
            // Make the assertion more robust to handle potential whitespace or formatting differences
            String errorMessage = ex.getMessage().toLowerCase();
            System.assert(errorMessage.contains('account') && errorMessage.contains('required'), 'Expected account validation message');
        }

        // 2) Bulk scenario: create multiple invoices in a loop to check bulkification friendliness
        List<Id> createdIds = new List<Id>();
        Test.setMock(HttpCalloutMock.class, new StubCalloutMock());
        Test.startTest();
        for (Integer i = 0; i < 5; i++) {
            GSTInvoiceService.InvoiceDTO dto = new GSTInvoiceService.InvoiceDTO();
            dto.accountId = acc.Id;
            dto.invoiceNumber = String.valueOf(2000 + i);
            dto.invoiceDate = Date.today();
            // Alternate between intra-state (TN) and inter-state (KA)
            if (Math.mod(i, 2) == 0) {
                dto.placeOfSupply = 'TN';
            } else {
                dto.placeOfSupply = 'KA';
            }

            GSTInvoiceService.LineItemDTO li = new GSTInvoiceService.LineItemDTO();
            li.productName = 'Prod Bulk ' + i;
            li.hsnCode = '900' + i;
            li.quantity = 2;
            li.unitPrice = 50;
            li.gstRatePercent = 5;

            dto.lineItem = li;

            Id idCreated = GSTInvoiceService.saveInvoice(dto);
            createdIds.add(idCreated);
        }
        Test.stopTest();

        System.assertEquals(5, createdIds.size(), 'Five invoices should be created in bulk loop');
    }
}
