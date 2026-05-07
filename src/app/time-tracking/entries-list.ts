import { Component, ChangeDetectionStrategy, inject } from '@angular/core';
import { TimeEntriesService } from './time-entries';
import { formatDurationMsAsHHMMSS } from './duration-format';

@Component({
  selector: 'app-entries-list',
  changeDetection: ChangeDetectionStrategy.OnPush,
  template: `
    @if (entries().length === 0) {
      <p class="empty">No time entries yet — start the timer above to log your first.</p>
    } @else {
      <ul aria-live="polite">
        @for (entry of entries(); track entry.id) {
          <li>
            <span>{{ format(entry.durationMs) }}</span>
            <button
              type="button"
              [attr.aria-label]="'Delete entry of duration ' + format(entry.durationMs)"
              (click)="remove(entry.id)"
            >Delete</button>
          </li>
        }
      </ul>
    }
  `,
})
export class EntriesList {
  private readonly service = inject(TimeEntriesService);

  readonly entries = this.service.entries;
  readonly format = formatDurationMsAsHHMMSS;

  remove(id: string): void {
    this.service.removeEntry(id);
  }
}
