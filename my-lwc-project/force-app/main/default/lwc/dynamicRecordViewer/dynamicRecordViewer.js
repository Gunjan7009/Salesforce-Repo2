import { LightningElement, api, wire } from "lwc";
import fetchRecords from "@salesforce/apex/DynamicRecordViewerController.fetchRecords";

export default class DynamicRecordViewer extends LightningElement {
  @api objectApiName = "Account";
  @api recordLimit = 5;
  records;
  error;

  @wire(fetchRecords, {
    objectApiName: "$objectApiName",
    recordLimit: "$recordLimit",
  })
  wiredRecords({ error, data }) {
    if (data) {
      this.records = data;
      this.error = undefined;
    } else if (error) {
      this.records = undefined;
      this.error = error;
    }
  }

  columns = [
    { label: "ID", fieldName: "Id", type: "text" },
    { label: "Name", fieldName: "Name", type: "text" },
    
  ];
}
