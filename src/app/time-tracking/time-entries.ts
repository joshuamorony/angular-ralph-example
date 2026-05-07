import { Injectable, signal, computed } from '@angular/core';
import { TimeEntry } from './time-entry';

@Injectable({ providedIn: 'root' })
export class TimeEntriesService {
  readonly entries = computed(() => [] as TimeEntry[]);

  addEntry(_input: Omit<TimeEntry, 'id'>): void {}

  removeEntry(_id: string): void {}
}
