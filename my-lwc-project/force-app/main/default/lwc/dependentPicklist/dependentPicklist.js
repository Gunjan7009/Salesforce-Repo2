import { LightningElement, track } from "lwc";
import getDependentPicklistValues from "@salesforce/apex/LocationPicklistController.getDependentPicklistValues";
import saveLocation from "@salesforce/apex/LocationPicklistController.saveLocation";
import { ShowToastEvent } from "lightning/platformShowToastEvent";

export default class DependentPicklist extends LightningElement {
  @track countries = [];
  @track states = [];
  @track selectedCountry = "";
  @track selectedState = "";
  countryStateMap = {};

  connectedCallback() {
    getDependentPicklistValues()
      .then((result) => {
        this.countryStateMap = result;
        this.countries = Object.keys(result).map((key) => ({
          label: key,
          value: key,
        }));
      })
      .catch((error) => {
        console.error("Error fetching picklist data: ", error);
      });
  }

  handleCountryChange(event) {
    this.selectedCountry = event.detail.value;
    this.states =
      this.countryStateMap[this.selectedCountry]?.map((state) => ({
        label: state,
        value: state,
      })) || [];
    this.selectedState = "";
  }

  handleStateChange(event) {
    this.selectedState = event.detail.value;
  }

  handleSave() {
    if (this.selectedCountry && this.selectedState) {
      saveLocation({
        country: this.selectedCountry,
        state: this.selectedState,
      })
        .then(() => {
          this.dispatchEvent(
            new ShowToastEvent({
              title: "Success",
              message: "Location record saved successfully!",
              variant: "success",
            })
          );
          this.selectedCountry = "";
          this.selectedState = "";
          this.states = [];
        })
        .catch((error) => {
          this.dispatchEvent(
            new ShowToastEvent({
              title: "Error",
              message: error.body.message,
              variant: "error",
            })
          );
        });
    } else {
      this.dispatchEvent(
        new ShowToastEvent({
          title: "Validation Error",
          message: "Please select both Country and State.",
          variant: "warning",
        })
      );
    }
  }

  get isStateDisabled() {
    return this.states.length === 0;
  }
}
