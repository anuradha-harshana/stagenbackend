package com.stagen.stagen.navigation;

import com.stagen.stagen.user.Role;

import jakarta.persistence.Column;
import jakarta.persistence.Convert;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

/** Table {@code navigation_items}: sidebar links per role, seeded by V6__seed_navigation.sql. */
@Entity
@Table(name = "navigation_items")
public class NavigationItem {

    @Id
    private Integer id;

    @Column(nullable = false)
    @Convert(converter = Role.Converter.class)
    private Role role;

    @Column(nullable = false)
    private String name;

    @Column(nullable = false)
    private String url;

    @Column(nullable = false)
    private String icon;

    @Column(name = "sort_order", nullable = false)
    private int sortOrder;

    protected NavigationItem() {
    }

    public Integer getId() {
        return id;
    }

    public Role getRole() {
        return role;
    }

    public String getName() {
        return name;
    }

    public String getUrl() {
        return url;
    }

    public String getIcon() {
        return icon;
    }

    public int getSortOrder() {
        return sortOrder;
    }
}
