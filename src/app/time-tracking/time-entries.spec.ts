import { TestBed } from '@angular/core/testing';
import { TimeEntriesService } from './time-entries';

describe('TimeEntriesService', () => {
  let service: TimeEntriesService;

  beforeEach(() => {
    TestBed.configureTestingModule({});
    service = TestBed.inject(TimeEntriesService);
  });

  it('starts with entries() returning an empty array', () => {
    expect(service.entries()).toEqual([]);
  });

  it('addEntry causes entries() to contain one item with matching fields and a non-empty id', () => {
    const input = { durationMs: 5000, startedAt: 1000, endedAt: 6000 };
    service.addEntry(input);

    const entries = service.entries();
    expect(entries.length).toBe(1);
    expect(entries[0].durationMs).toBe(5000);
    expect(entries[0].startedAt).toBe(1000);
    expect(entries[0].endedAt).toBe(6000);
    expect(entries[0].id).toBeTruthy();
    expect(typeof entries[0].id).toBe('string');
  });

  it('two consecutive addEntry calls produce different id values', () => {
    service.addEntry({ durationMs: 1000, startedAt: 0, endedAt: 1000 });
    service.addEntry({ durationMs: 2000, startedAt: 1000, endedAt: 3000 });

    const entries = service.entries();
    expect(entries.length).toBe(2);
    expect(entries[0].id).not.toBe(entries[1].id);
  });

  it('after adding two entries, entries() is ordered newest-first', () => {
    service.addEntry({ durationMs: 1000, startedAt: 0, endedAt: 1000 });
    service.addEntry({ durationMs: 2000, startedAt: 1000, endedAt: 3000 });

    const entries = service.entries();
    expect(entries[0].durationMs).toBe(2000);
    expect(entries[1].durationMs).toBe(1000);
  });

  it('removeEntry removes only the entry with the matching id', () => {
    service.addEntry({ durationMs: 1000, startedAt: 0, endedAt: 1000 });
    service.addEntry({ durationMs: 2000, startedAt: 1000, endedAt: 3000 });

    const entries = service.entries();
    const idToRemove = entries[1].id;
    const remainingEntry = entries[0];

    service.removeEntry(idToRemove);

    expect(service.entries().length).toBe(1);
    expect(service.entries()[0].id).toBe(remainingEntry.id);
  });

  it('removeEntry for a non-existent id is a no-op', () => {
    service.addEntry({ durationMs: 1000, startedAt: 0, endedAt: 1000 });
    const entriesBefore = service.entries();

    service.removeEntry('non-existent-id');

    const entriesAfter = service.entries();
    expect(entriesAfter.length).toBe(entriesBefore.length);
    expect(entriesAfter[0].id).toBe(entriesBefore[0].id);
  });
});
