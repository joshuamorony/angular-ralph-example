import { Component, ChangeDetectionStrategy } from '@angular/core';
import { TimerWidget } from '../time-tracking/timer-widget';
import { EntriesList } from '../time-tracking/entries-list';

@Component({
  selector: 'app-home',
  changeDetection: ChangeDetectionStrategy.OnPush,
  imports: [TimerWidget, EntriesList],
  template: `
    <h1>Time tracker</h1>
    <app-timer-widget />
    <app-entries-list />
  `,
})
export class HomePage {}
