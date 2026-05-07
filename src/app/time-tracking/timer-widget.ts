import { Component, ChangeDetectionStrategy } from '@angular/core';

@Component({
  selector: 'app-timer-widget',
  changeDetection: ChangeDetectionStrategy.OnPush,
  template: `<div></div>`,
})
export class TimerWidget {}
