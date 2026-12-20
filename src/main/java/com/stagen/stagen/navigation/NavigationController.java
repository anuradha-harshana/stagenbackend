package com.stagen.stagen.navigation;

import java.util.List;

import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import com.stagen.stagen.common.ApiException;
import com.stagen.stagen.user.Role;

/** Replaces the frontend's /api/navbar?role=... (data/navbar/navbar.json). */
@RestController
@RequestMapping("/api/navbar")
public class NavigationController {

    private final NavigationItemRepository items;

    public NavigationController(NavigationItemRepository items) {
        this.items = items;
    }

    @GetMapping
    public List<NavigationItemResponse> forRole(@RequestParam String role) {
        Role parsed;
        try {
            parsed = Role.fromValue(role);
        } catch (IllegalArgumentException e) {
            throw new ApiException(HttpStatus.BAD_REQUEST, "Unknown role: " + role);
        }
        return items.findByRoleOrderBySortOrder(parsed).stream()
                .map(NavigationItemResponse::from)
                .toList();
    }

    /** Same shape as the frontend's NavbarProps. */
    public record NavigationItemResponse(String id, String name, String url, String icon) {
        static NavigationItemResponse from(NavigationItem item) {
            return new NavigationItemResponse(String.valueOf(item.getId()), item.getName(), item.getUrl(),
                    item.getIcon());
        }
    }
}
