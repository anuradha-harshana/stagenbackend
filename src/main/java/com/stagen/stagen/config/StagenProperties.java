package com.stagen.stagen.config;

import java.util.List;

import org.springframework.boot.context.properties.ConfigurationProperties;

/** App settings bound from the {@code stagen.*} keys in application.properties. */
@ConfigurationProperties(prefix = "stagen")
public record StagenProperties(Cors cors) {

    public record Cors(List<String> allowedOrigins) {
    }
}
