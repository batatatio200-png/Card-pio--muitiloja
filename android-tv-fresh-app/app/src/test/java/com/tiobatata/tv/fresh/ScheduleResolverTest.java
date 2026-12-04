package com.tiobatata.tv.fresh;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNull;

import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalTime;
import java.time.ZoneId;
import java.util.Arrays;
import java.util.Collections;
import org.junit.Test;

public class ScheduleResolverTest {
    private static final Instant NOW = Instant.parse("2026-11-25T15:00:00Z");
    private static final Instant FUTURE = Instant.parse("2027-01-01T00:00:00Z");

    private ScheduleResolver.Snapshot snapshot(boolean proof, boolean challenge, boolean paired,
            boolean terminalActive, boolean licenseActive, Instant licenseExpiry,
            boolean keyActive, Instant keyExpiry, boolean assigned, boolean screenActive,
            String terminalStore, String licenseStore, String screenStore,
            java.util.List<ScheduleResolver.ScheduleSlot> slots,
            java.util.List<ScheduleResolver.PlaylistLink> links,
            java.util.List<ScheduleResolver.Playlist> playlists) {
        return new ScheduleResolver.Snapshot(proof, challenge, paired, terminalActive, licenseActive,
                licenseExpiry, keyActive, keyExpiry, assigned, screenActive, terminalStore,
                licenseStore, screenStore, "screen-1", "Screen A", "Store TV", slots, links, playlists);
    }

    private ScheduleResolver.ScheduleSlot slot(String playlist, boolean active, int isoDay,
            String start, String end, LocalDate from, LocalDate until) {
        return new ScheduleResolver.ScheduleSlot(playlist, active, Collections.singletonList(isoDay),
                LocalTime.parse(start), LocalTime.parse(end), ZoneId.of("UTC"), from, until);
    }

    private ScheduleResolver.PlaylistLink link(String playlist, int order, boolean active) {
        return new ScheduleResolver.PlaylistLink(playlist, order, active);
    }

    private ScheduleResolver.Playlist playlist(String id, boolean active, int itemCount) {
        return new ScheduleResolver.Playlist(id, "Program " + id, active, itemCount);
    }

    private ScheduleResolver.Snapshot valid(java.util.List<ScheduleResolver.ScheduleSlot> slots,
            java.util.List<ScheduleResolver.PlaylistLink> links,
            java.util.List<ScheduleResolver.Playlist> playlists) {
        return snapshot(true, true, true, true, true, null, true, FUTURE, true, true,
                "store-1", "store-1", "store-1", slots, links, playlists);
    }

    @Test public void usesMatchingScheduledPlaylistBeforeFallbackLink() {
        ScheduleResolver.Snapshot input = valid(
                Collections.singletonList(slot("scheduled", true, 3, "14:00", "16:00", null, null)),
                Collections.singletonList(link("fallback", 0, true)),
                Arrays.asList(playlist("scheduled", true, 2), playlist("fallback", true, 1)));
        ScheduleResolver.Result out = ScheduleResolver.resolve(input, NOW);
        assertEquals(ScheduleResolver.State.READY, out.state);
        assertEquals("scheduled", out.playlistId);
        assertEquals("screen-1", out.screenId);
    }

    @Test public void withoutMatchingSlotUsesFirstActiveLinkedPlaylistAsWebPlayerDoes() {
        ScheduleResolver.Snapshot input = valid(Collections.emptyList(),
                Arrays.asList(link("second", 2, true), link("off", 0, false), link("first", 1, true)),
                Arrays.asList(playlist("first", true, 1), playlist("second", true, 1)));
        ScheduleResolver.Result out = ScheduleResolver.resolve(input, NOW);
        assertEquals(ScheduleResolver.State.READY, out.state);
        assertEquals("first", out.playlistId);
    }

    @Test public void overlappingActiveSlotsFailClosed() {
        ScheduleResolver.Snapshot input = valid(Arrays.asList(
                slot("one", true, 3, "14:00", "16:00", null, null),
                slot("two", true, 3, "14:30", "15:30", null, null)),
                Collections.singletonList(link("fallback", 0, true)),
                Arrays.asList(playlist("one", true, 1), playlist("two", true, 1)));
        assertEquals(ScheduleResolver.Reason.AMBIGUOUS_ACTIVE_SCHEDULE,
                ScheduleResolver.resolve(input, NOW).reason);
    }

    @Test public void rejectsMissingDeviceProofAndExpiredOrReplayedChallenge() {
        ScheduleResolver.Snapshot unproved = snapshot(false, true, true, true, true, null, true, FUTURE,
                true, true, "store-1", "store-1", "store-1", Collections.emptyList(),
                Collections.emptyList(), Collections.emptyList());
        assertEquals(ScheduleResolver.Reason.DEVICE_PROOF_NOT_VERIFIED,
                ScheduleResolver.resolve(unproved, NOW).reason);
        ScheduleResolver.Snapshot replay = snapshot(true, false, true, true, true, null, true, FUTURE,
                true, true, "store-1", "store-1", "store-1", Collections.emptyList(),
                Collections.emptyList(), Collections.emptyList());
        assertEquals(ScheduleResolver.Reason.CHALLENGE_EXPIRED_OR_REPLAYED,
                ScheduleResolver.resolve(replay, NOW).reason);
    }

    @Test public void rejectsUnpairedRevokedAndExpiredEntitlements() {
        assertEquals(ScheduleResolver.Reason.TERMINAL_NOT_PAIRED_OR_INACTIVE,
                ScheduleResolver.resolve(snapshot(true, true, false, true, true, null, true, FUTURE,
                        true, true, "store-1", "store-1", "store-1", Collections.emptyList(),
                        Collections.emptyList(), Collections.emptyList()), NOW).reason);
        assertEquals(ScheduleResolver.Reason.LICENSE_NOT_ACTIVE_OR_EXPIRED,
                ScheduleResolver.resolve(snapshot(true, true, true, true, false, null, true, FUTURE,
                        true, true, "store-1", "store-1", "store-1", Collections.emptyList(),
                        Collections.emptyList(), Collections.emptyList()), NOW).reason);
        assertEquals(ScheduleResolver.Reason.LICENSE_NOT_ACTIVE_OR_EXPIRED,
                ScheduleResolver.resolve(snapshot(true, true, true, true, true, NOW, true, FUTURE,
                        true, true, "store-1", "store-1", "store-1", Collections.emptyList(),
                        Collections.emptyList(), Collections.emptyList()), NOW).reason);
        assertEquals(ScheduleResolver.Reason.DEVICE_KEY_REVOKED_OR_EXPIRED,
                ScheduleResolver.resolve(snapshot(true, true, true, true, true, null, false, FUTURE,
                        true, true, "store-1", "store-1", "store-1", Collections.emptyList(),
                        Collections.emptyList(), Collections.emptyList()), NOW).reason);
        assertEquals(ScheduleResolver.Reason.DEVICE_KEY_REVOKED_OR_EXPIRED,
                ScheduleResolver.resolve(snapshot(true, true, true, true, true, null, true, NOW,
                        true, true, "store-1", "store-1", "store-1", Collections.emptyList(),
                        Collections.emptyList(), Collections.emptyList()), NOW).reason);
    }

    @Test public void rejectsScreenRevocationAndCrossStoreBinding() {
        assertEquals(ScheduleResolver.Reason.SCREEN_NOT_ASSIGNED_OR_INACTIVE,
                ScheduleResolver.resolve(snapshot(true, true, true, true, true, null, true, FUTURE,
                        true, false, "store-1", "store-1", "store-1", Collections.emptyList(),
                        Collections.emptyList(), Collections.emptyList()), NOW).reason);
        assertEquals(ScheduleResolver.Reason.STORE_BINDING_MISMATCH,
                ScheduleResolver.resolve(snapshot(true, true, true, true, true, null, true, FUTURE,
                        true, true, "store-1", "store-other", "store-1", Collections.emptyList(),
                        Collections.emptyList(), Collections.emptyList()), NOW).reason);
    }

    @Test public void emptyScheduleAndEmptyProgramClearOldContent() {
        ScheduleResolver.Result noSchedule = ScheduleResolver.resolve(
                valid(Collections.emptyList(), Collections.emptyList(), Collections.emptyList()), NOW);
        assertEquals(ScheduleResolver.State.EMPTY, noSchedule.state);
        assertEquals(ScheduleResolver.Reason.EMPTY_SCHEDULE, noSchedule.reason);
        assertNull(noSchedule.playlistId);

        ScheduleResolver.Result noItems = ScheduleResolver.resolve(valid(Collections.emptyList(),
                Collections.singletonList(link("empty", 0, true)),
                Collections.singletonList(playlist("empty", true, 0))), NOW);
        assertEquals(ScheduleResolver.State.EMPTY, noItems.state);
        assertEquals(ScheduleResolver.Reason.EMPTY_PROGRAM, noItems.reason);
        assertEquals("empty", noItems.playlistId);
    }

    @Test public void missingOrInactiveSelectedPlaylistIsNotSilentlyReplaced() {
        ScheduleResolver.Result missing = ScheduleResolver.resolve(valid(Collections.emptyList(),
                Collections.singletonList(link("missing", 0, true)), Collections.emptyList()), NOW);
        assertEquals(ScheduleResolver.Reason.SELECTED_PLAYLIST_UNAVAILABLE, missing.reason);
        ScheduleResolver.Result inactive = ScheduleResolver.resolve(valid(Collections.emptyList(),
                Collections.singletonList(link("off", 0, true)),
                Collections.singletonList(playlist("off", false, 3))), NOW);
        assertEquals(ScheduleResolver.Reason.SELECTED_PLAYLIST_UNAVAILABLE, inactive.reason);
    }
}
