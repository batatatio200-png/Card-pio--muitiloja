package com.tiobatata.tv.fresh;

import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalTime;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;
import java.util.Objects;

/**
 * Pure, read-only resolution of a schedule snapshot returned by a future trusted
 * server adapter. Resolution prefers one matching active scheduled slot, then
 * uses the first active screen-playlist link as the current web player does;
 * overlapping active slots fail closed. This class does not authenticate devices
 * or call the backend. A snapshot may be constructed only inside this package, after the adapter has
 * verified the server response and device proof. The UI must keep using the
 * fail-closed UnconfiguredStoreProgrammingSource until that adapter is reviewed.
 */
public final class ScheduleResolver {
    private ScheduleResolver() { }

    public enum State { READY, EMPTY, UNAVAILABLE }

    public enum Reason {
        NONE,
        DEVICE_PROOF_NOT_VERIFIED,
        TERMINAL_NOT_PAIRED_OR_INACTIVE,
        LICENSE_NOT_ACTIVE_OR_EXPIRED,
        DEVICE_KEY_REVOKED_OR_EXPIRED,
        CHALLENGE_EXPIRED_OR_REPLAYED,
        SCREEN_NOT_ASSIGNED_OR_INACTIVE,
        STORE_BINDING_MISMATCH,
        AMBIGUOUS_ACTIVE_SCHEDULE,
        SELECTED_PLAYLIST_UNAVAILABLE,
        EMPTY_SCHEDULE,
        EMPTY_PROGRAM
    }

    public static final class Result {
        public final State state;
        public final Reason reason;
        public final String screenId;
        public final String playlistId;
        public final String programName;

        private Result(State state, Reason reason, String screenId, String playlistId, String programName) {
            this.state = state;
            this.reason = reason;
            this.screenId = screenId;
            this.playlistId = playlistId;
            this.programName = programName;
        }

        private static Result denied(Reason reason) {
            return new Result(State.UNAVAILABLE, reason, null, null, null);
        }
    }

    /**
     * Package-private on purpose: this is a testable server-response model, not
     * a wire object and not a place to feed terminal UUIDs or URL parameters.
     */
    static final class Snapshot {
        final boolean deviceProofVerified;
        final boolean challengeValidAndUnused;
        final boolean terminalPaired;
        final boolean terminalActive;
        final boolean licenseActive;
        final Instant licenseExpiresAt;
        final boolean deviceKeyActive;
        final Instant deviceKeyExpiresAt;
        final boolean screenAssigned;
        final boolean screenActive;
        final String terminalStoreId;
        final String licenseStoreId;
        final String screenStoreId;
        final String screenId;
        final String screenName;
        final String programName;
        final List<ScheduleSlot> slots;
        final List<PlaylistLink> links;
        final List<Playlist> playlists;

        Snapshot(boolean deviceProofVerified, boolean challengeValidAndUnused,
                 boolean terminalPaired, boolean terminalActive, boolean licenseActive,
                 Instant licenseExpiresAt, boolean deviceKeyActive, Instant deviceKeyExpiresAt,
                 boolean screenAssigned, boolean screenActive, String terminalStoreId,
                 String licenseStoreId, String screenStoreId, String screenId,
                 String screenName, String programName, List<ScheduleSlot> slots,
                 List<PlaylistLink> links, List<Playlist> playlists) {
            this.deviceProofVerified = deviceProofVerified;
            this.challengeValidAndUnused = challengeValidAndUnused;
            this.terminalPaired = terminalPaired;
            this.terminalActive = terminalActive;
            this.licenseActive = licenseActive;
            this.licenseExpiresAt = licenseExpiresAt;
            this.deviceKeyActive = deviceKeyActive;
            this.deviceKeyExpiresAt = deviceKeyExpiresAt;
            this.screenAssigned = screenAssigned;
            this.screenActive = screenActive;
            this.terminalStoreId = terminalStoreId;
            this.licenseStoreId = licenseStoreId;
            this.screenStoreId = screenStoreId;
            this.screenId = screenId;
            this.screenName = screenName;
            this.programName = programName;
            this.slots = immutable(slots);
            this.links = immutable(links);
            this.playlists = immutable(playlists);
        }
    }

    static final class ScheduleSlot {
        final String playlistId;
        final boolean active;
        final List<Integer> isoDays;
        final LocalTime startsAt;
        final LocalTime endsAt;
        final ZoneId zone;
        final LocalDate activeFrom;
        final LocalDate activeUntil;

        ScheduleSlot(String playlistId, boolean active, List<Integer> isoDays,
                     LocalTime startsAt, LocalTime endsAt, ZoneId zone,
                     LocalDate activeFrom, LocalDate activeUntil) {
            this.playlistId = Objects.requireNonNull(playlistId, "playlistId");
            this.active = active;
            this.isoDays = immutable(isoDays);
            this.startsAt = Objects.requireNonNull(startsAt, "startsAt");
            this.endsAt = Objects.requireNonNull(endsAt, "endsAt");
            this.zone = Objects.requireNonNull(zone, "zone");
            this.activeFrom = activeFrom;
            this.activeUntil = activeUntil;
            if (this.isoDays.isEmpty() || this.isoDays.stream().anyMatch(day -> day < 1 || day > 7)
                    || !startsAt.isBefore(endsAt)) {
                throw new IllegalArgumentException("Invalid schedule slot");
            }
        }

        boolean matches(Instant now) {
            if (!active) return false;
            java.time.ZonedDateTime local = now.atZone(zone);
            LocalDate date = local.toLocalDate();
            return isoDays.contains(local.getDayOfWeek().getValue())
                    && (activeFrom == null || !date.isBefore(activeFrom))
                    && (activeUntil == null || !date.isAfter(activeUntil))
                    && !local.toLocalTime().isBefore(startsAt)
                    && local.toLocalTime().isBefore(endsAt);
        }
    }

    static final class PlaylistLink {
        final String playlistId;
        final int sortOrder;
        final boolean active;
        PlaylistLink(String playlistId, int sortOrder, boolean active) {
            this.playlistId = Objects.requireNonNull(playlistId, "playlistId");
            this.sortOrder = sortOrder;
            this.active = active;
        }
    }

    static final class Playlist {
        final String id;
        final String name;
        final boolean active;
        final int activeCompatibleItems;
        Playlist(String id, String name, boolean active, int activeCompatibleItems) {
            this.id = Objects.requireNonNull(id, "id");
            this.name = Objects.requireNonNull(name, "name");
            this.active = active;
            if (activeCompatibleItems < 0) throw new IllegalArgumentException("negative item count");
            this.activeCompatibleItems = activeCompatibleItems;
        }
    }

    public static Result resolve(Snapshot snapshot, Instant now) {
        Objects.requireNonNull(now, "now");
        if (snapshot == null) return Result.denied(Reason.DEVICE_PROOF_NOT_VERIFIED);
        if (!snapshot.deviceProofVerified) return Result.denied(Reason.DEVICE_PROOF_NOT_VERIFIED);
        if (!snapshot.challengeValidAndUnused) return Result.denied(Reason.CHALLENGE_EXPIRED_OR_REPLAYED);
        if (!snapshot.terminalPaired || !snapshot.terminalActive)
            return Result.denied(Reason.TERMINAL_NOT_PAIRED_OR_INACTIVE);
        if (!snapshot.licenseActive || expired(snapshot.licenseExpiresAt, now))
            return Result.denied(Reason.LICENSE_NOT_ACTIVE_OR_EXPIRED);
        if (!snapshot.deviceKeyActive || expired(snapshot.deviceKeyExpiresAt, now))
            return Result.denied(Reason.DEVICE_KEY_REVOKED_OR_EXPIRED);
        if (!snapshot.screenAssigned || !snapshot.screenActive || blank(snapshot.screenId))
            return Result.denied(Reason.SCREEN_NOT_ASSIGNED_OR_INACTIVE);
        if (blank(snapshot.terminalStoreId) || blank(snapshot.licenseStoreId) || blank(snapshot.screenStoreId)
                || !snapshot.terminalStoreId.equals(snapshot.licenseStoreId)
                || !snapshot.terminalStoreId.equals(snapshot.screenStoreId))
            return Result.denied(Reason.STORE_BINDING_MISMATCH);

        List<ScheduleSlot> matches = new ArrayList<>();
        for (ScheduleSlot slot : snapshot.slots) if (slot.matches(now)) matches.add(slot);
        if (matches.size() > 1) return Result.denied(Reason.AMBIGUOUS_ACTIVE_SCHEDULE);

        String selectedId;
        if (matches.size() == 1) {
            selectedId = matches.get(0).playlistId;
        } else {
            List<PlaylistLink> orderedLinks = new ArrayList<>();
            for (PlaylistLink link : snapshot.links) if (link.active) orderedLinks.add(link);
            orderedLinks.sort(Comparator.comparingInt((PlaylistLink link) -> link.sortOrder)
                    .thenComparing(link -> link.playlistId));
            if (orderedLinks.isEmpty()) return new Result(State.EMPTY, Reason.EMPTY_SCHEDULE,
                    snapshot.screenId, null, snapshot.programName);
            selectedId = orderedLinks.get(0).playlistId;
        }

        Playlist selected = null;
        for (Playlist playlist : snapshot.playlists) {
            if (playlist.id.equals(selectedId)) { selected = playlist; break; }
        }
        if (selected == null || !selected.active)
            return Result.denied(Reason.SELECTED_PLAYLIST_UNAVAILABLE);
        String name = blank(selected.name) ? snapshot.programName : selected.name;
        if (selected.activeCompatibleItems == 0)
            return new Result(State.EMPTY, Reason.EMPTY_PROGRAM, snapshot.screenId, selected.id, name);
        return new Result(State.READY, Reason.NONE, snapshot.screenId, selected.id, name);
    }

    private static boolean expired(Instant expiry, Instant now) { return expiry != null && !expiry.isAfter(now); }
    private static boolean blank(String value) { return value == null || value.trim().isEmpty(); }
    private static <T> List<T> immutable(List<T> source) {
        Objects.requireNonNull(source, "list");
        return Collections.unmodifiableList(new ArrayList<>(source));
    }
}
