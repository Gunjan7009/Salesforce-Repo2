import { LightningElement, api } from "lwc";

export default class DataTableComponent extends LightningElement {
  @api records;
  @api columns;
}
