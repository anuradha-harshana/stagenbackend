package com.stagen.stagen.user;

import java.util.UUID;

/** The user shape the frontend works with ({@code lib/types/types.ts} User), without the password. */
public record UserResponse(UUID id, String username, String email, Role role, UserStatus status, UUID companyId) {

    public static UserResponse from(User user) {
        return new UserResponse(user.getId(), user.getUsername(), user.getEmail(), user.getRole(),
                user.getStatus(), user.getCompanyId());
    }
}
