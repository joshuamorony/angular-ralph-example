import { Injectable, signal, computed } from '@angular/core';
import { TimeEntry } from './time-entry';

@Injectable({ providedIn: 'root' })
export class TimeEntriesService {
  private readonly store = signal<TimeEntry[]>([]);

  readonly entries = computed(() => [...this.store()].reverse());

  addEntry(input: Omit<TimeEntry, 'id'>): void {
    this.store.update((current) => [
      ...current,
      { ...input, id: crypto.randomUUID() },
    ]);
  }

  removeEntry(id: string): void {
    this.store.update((current) => current.filter((e) => e.id !== id));
  }
}
