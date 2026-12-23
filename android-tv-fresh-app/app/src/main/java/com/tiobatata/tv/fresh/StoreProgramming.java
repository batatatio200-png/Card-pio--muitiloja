package com.tiobatata.tv.fresh;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Objects;

/**
 * App-side presentation model for one resolved TV program.
 * This is not a backend wire format; a reviewed authenticated adapter must map
 * its server response into this immutable model.
 */
public final class StoreProgramming {
    public enum MediaType { NONE, IMAGE, VIDEO }

    public static final class Slide {
        public final String title;
        public final String description;
        public final MediaType mediaType;
        public final String mediaUrl;
        public final String linkUrl;
        public final int displaySeconds;

        public Slide(String title, String description, MediaType mediaType,
                     String mediaUrl, String linkUrl, int displaySeconds) {
            this.title = requireText(title, "title");
            this.description = description == null ? "" : description;
            this.mediaType = Objects.requireNonNull(mediaType, "mediaType");
            this.mediaUrl = mediaUrl;
            this.linkUrl = linkUrl;
            if (displaySeconds < 5 || displaySeconds > 300) {
                throw new IllegalArgumentException("displaySeconds must be between 5 and 300");
            }
            if (mediaType != MediaType.NONE && (mediaUrl == null || mediaUrl.trim().isEmpty())) {
                throw new IllegalArgumentException("mediaUrl is required for image/video slides");
            }
            this.displaySeconds = displaySeconds;
        }
    }

    public final String storeName;
    public final String screenName;
    public final String programName;
    public final List<Slide> slides;

    public StoreProgramming(String storeName, String screenName, String programName, List<Slide> slides) {
        this.storeName = requireText(storeName, "storeName");
        this.screenName = requireText(screenName, "screenName");
        this.programName = requireText(programName, "programName");
        Objects.requireNonNull(slides, "slides");
        this.slides = Collections.unmodifiableList(new ArrayList<>(slides));
    }

    private static String requireText(String value, String field) {
        if (value == null || value.trim().isEmpty()) {
            throw new IllegalArgumentException(field + " must not be blank");
        }
        return value;
    }
}
