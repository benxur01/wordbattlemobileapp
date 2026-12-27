package uz.wordbattle.protection;

import com.fasterxml.jackson.databind.ObjectMapper;
import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.lang.NonNull;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;
import uz.wordbattle.config.AppProperties;

/**
 * How fast one address may send requests, whatever they are and whoever they are
 * from. Ahead of everything that reads a token, because reading one is a
 * question to the database.
 *
 * <p>It is the wide one of two — {@link AccountRateLimiter} is the narrow one —
 * since the players of a school or of a mobile operator all come from the same
 * address, and open the app in the same minute.
 */
@Component
public class AddressRateLimiter extends OncePerRequestFilter {

    private static final Logger log = LoggerFactory.getLogger(AddressRateLimiter.class);
    private static final int MAX_ADDRESSES = 100_000;

    private final KeyedBuckets<String> buckets;
    private final ObjectMapper mapper;

    public AddressRateLimiter(AppProperties props, ObjectMapper mapper) {
        AppProperties.Protection.Requests limits = props.protection().requests();
        this.mapper = mapper;
        // Neither line names the address: the privacy policy says it is used in
        // memory and nowhere else, and a log is kept.
        this.buckets = new KeyedBuckets<>(
                limits.perAddressPerSecond(),
                limits.perAddressBurst(),
                MAX_ADDRESSES,
                address -> log.warn("Request limit reached by one address; further refusals are counted"),
                refused -> log.warn("Request limit on one address lifted after refusing {} request(s)", refused));
    }

    @Override
    protected void doFilterInternal(
            @NonNull HttpServletRequest request,
            @NonNull HttpServletResponse response,
            @NonNull FilterChain chain)
            throws ServletException, IOException {
        if (buckets.tryTake(ClientAddress.of(request))) {
            chain.doFilter(request, response);
        } else {
            refuse(response, mapper);
        }
    }

    static void refuse(HttpServletResponse response, ObjectMapper mapper) throws IOException {
        response.setHeader(HttpHeaders.RETRY_AFTER, "1");
        Refusals.write(
                response, mapper, HttpStatus.TOO_MANY_REQUESTS, "too_many_requests", "Juda ko'p so'rov — biroz kuting");
    }

    @Scheduled(fixedDelay = 5 * 60 * 1000L)
    void forgetIdleAddresses() {
        buckets.sweep();
    }
}
