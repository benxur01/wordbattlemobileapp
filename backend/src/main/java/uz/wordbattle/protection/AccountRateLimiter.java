package uz.wordbattle.protection;

import com.fasterxml.jackson.databind.ObjectMapper;
import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.lang.NonNull;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.security.core.Authentication;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;
import uz.wordbattle.auth.AuthPrincipal;
import uz.wordbattle.config.AppProperties;

/**
 * How fast one account may send requests, from however many addresses. The app
 * makes ten or so as it starts, and the most it ever does in a row is one per
 * seat of a tournament being organised, each after the answer to the one before.
 *
 * <p>Right behind the filter that says who is asking. A request with no usable
 * token is nobody's, and {@link AddressRateLimiter} has counted it already.
 */
@Component
public class AccountRateLimiter extends OncePerRequestFilter {

    private static final Logger log = LoggerFactory.getLogger(AccountRateLimiter.class);
    private static final int MAX_ACCOUNTS = 100_000;

    private final KeyedBuckets<Long> buckets;
    private final ObjectMapper mapper;

    public AccountRateLimiter(AppProperties props, ObjectMapper mapper) {
        AppProperties.Protection.Requests limits = props.protection().requests();
        this.mapper = mapper;
        this.buckets = new KeyedBuckets<>(
                limits.perAccountPerSecond(),
                limits.perAccountBurst(),
                MAX_ACCOUNTS,
                userId -> log.warn("Request limit reached by user {}; further refusals are counted", userId),
                refused -> log.warn("Request limit on one user lifted after refusing {} request(s)", refused));
    }

    @Override
    protected void doFilterInternal(
            @NonNull HttpServletRequest request,
            @NonNull HttpServletResponse response,
            @NonNull FilterChain chain)
            throws ServletException, IOException {
        Authentication authentication = SecurityContextHolder.getContext().getAuthentication();
        if (authentication == null
                || !(authentication.getPrincipal() instanceof AuthPrincipal principal)
                || buckets.tryTake(principal.userId())) {
            chain.doFilter(request, response);
        } else {
            AddressRateLimiter.refuse(response, mapper);
        }
    }

    @Scheduled(fixedDelay = 5 * 60 * 1000L)
    void forgetIdleAccounts() {
        buckets.sweep();
    }
}
