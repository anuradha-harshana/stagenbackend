package com.stagen.stagen.navigation;

import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.List;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;

import com.stagen.stagen.user.Role;

@WebMvcTest(NavigationController.class)
class NavigationControllerTest {

    @Autowired
    MockMvc mvc;

    @MockitoBean
    NavigationItemRepository items;

    @Test
    void returnsMenuForRoleInFrontendShape() throws Exception {
        NavigationItem item = mock(NavigationItem.class);
        when(item.getId()).thenReturn(1);
        when(item.getName()).thenReturn("Dashboard");
        when(item.getUrl()).thenReturn("/company/dashboard");
        when(item.getIcon()).thenReturn("LayoutDashboard");
        when(items.findByRoleOrderBySortOrder(Role.COMPANY)).thenReturn(List.of(item));

        mvc.perform(get("/api/navbar").param("role", "company"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$[0].id").value("1"))
                .andExpect(jsonPath("$[0].url").value("/company/dashboard"));
    }

    @Test
    void unknownRoleIs400() throws Exception {
        mvc.perform(get("/api/navbar").param("role", "nobody"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.message").value("Unknown role: nobody"));
    }
}
