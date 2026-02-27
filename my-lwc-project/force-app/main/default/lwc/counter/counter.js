import { LightningElement, track } from 'lwc';

export default class Counter extends LightningElement {
  @track count = 0;

  increment() {
    this.count += 1;
  }

  decrement() {
    this.count -= 1;
  }
}