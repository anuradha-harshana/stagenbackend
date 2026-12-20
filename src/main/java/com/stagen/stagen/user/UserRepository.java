package com.stagen.stagen.user;

import java.util.Optional;
import java.util.UUID;

import org.springframework.data.jpa.repository.JpaRepository;

public interface UserRepository extends JpaRepository<User, UUID> {

    /** {@code email} is citext, so this match ignores case. */
    Optional<User> findByEmail(String email);

    boolean existsByEmail(String email);
}
