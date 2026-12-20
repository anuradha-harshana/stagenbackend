package com.stagen.stagen.common;

import java.util.Map;

import com.fasterxml.jackson.annotation.JsonInclude;

/**
 * Error body. {@code message} is what the frontend already reads ({@code { message }});
 * {@code errors} lists field problems for validation failures.
 */
@JsonInclude(JsonInclude.Include.NON_EMPTY)
public record ErrorResponse(String message, Map<String, String> errors) {

    public static ErrorResponse of(String message) {
        return new ErrorResponse(message, Map.of());
    }
}
