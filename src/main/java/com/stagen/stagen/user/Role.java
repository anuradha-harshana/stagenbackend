package com.stagen.stagen.user;

import java.util.Arrays;

import com.fasterxml.jackson.annotation.JsonValue;

/** Mirrors the Postgres {@code user_role} enum; {@link #value()} is the stored string. */
public enum Role {
    ADMIN("admin"),
    COMPANY("company"),
    COMPANY_MANAGEMENT("company-management"),
    SUPERVISOR("supervisor"),
    CUSTOMER("customer");

    private final String value;

    Role(String value) {
        this.value = value;
    }

    @JsonValue
    public String value() {
        return value;
    }

    /** Spring Security authority, e.g. {@code ROLE_company-management}; use with hasRole("company-management"). */
    public String authority() {
        return "ROLE_" + value;
    }

    public static Role fromValue(String value) {
        return Arrays.stream(values())
                .filter(r -> r.value.equals(value))
                .findFirst()
                .orElseThrow(() -> new IllegalArgumentException("Unknown role: " + value));
    }

    @jakarta.persistence.Converter(autoApply = true)
    public static class Converter implements jakarta.persistence.AttributeConverter<Role, String> {
        @Override
        public String convertToDatabaseColumn(Role role) {
            return role == null ? null : role.value;
        }

        @Override
        public Role convertToEntityAttribute(String value) {
            return value == null ? null : fromValue(value);
        }
    }
}
