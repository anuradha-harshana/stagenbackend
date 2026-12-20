package com.stagen.stagen.user;

import java.util.Arrays;

import com.fasterxml.jackson.annotation.JsonValue;

/** Mirrors the Postgres {@code user_status} enum ('Active', 'Pending', 'Suspended'). */
public enum UserStatus {
    ACTIVE("Active"),
    PENDING("Pending"),
    SUSPENDED("Suspended");

    private final String value;

    UserStatus(String value) {
        this.value = value;
    }

    @JsonValue
    public String value() {
        return value;
    }

    public static UserStatus fromValue(String value) {
        return Arrays.stream(values())
                .filter(s -> s.value.equals(value))
                .findFirst()
                .orElseThrow(() -> new IllegalArgumentException("Unknown status: " + value));
    }

    @jakarta.persistence.Converter(autoApply = true)
    public static class Converter implements jakarta.persistence.AttributeConverter<UserStatus, String> {
        @Override
        public String convertToDatabaseColumn(UserStatus status) {
            return status == null ? null : status.value;
        }

        @Override
        public UserStatus convertToEntityAttribute(String value) {
            return value == null ? null : fromValue(value);
        }
    }
}
