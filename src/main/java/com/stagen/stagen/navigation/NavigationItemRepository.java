package com.stagen.stagen.navigation;

import java.util.List;

import org.springframework.data.jpa.repository.JpaRepository;

import com.stagen.stagen.user.Role;

public interface NavigationItemRepository extends JpaRepository<NavigationItem, Integer> {

    List<NavigationItem> findByRoleOrderBySortOrder(Role role);
}
