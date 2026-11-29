package uz.wordbattle.user;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import java.time.Instant;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import uz.wordbattle.common.ApiException;

class FavoriteWordServiceTest {

    private FavoriteWordRepository repository;
    private FavoriteWordService service;

    @BeforeEach
    void setUp() {
        repository = mock(FavoriteWordRepository.class);
        service = new FavoriteWordService(repository);
    }

    @Test
    void bookmarksNormalizedWordAndRejectsInvalidInput() {
        when(repository.findById(new FavoriteWord.Key(7L, "xenon"))).thenReturn(Optional.empty());
        when(repository.countByUserId(7L)).thenReturn(0L);
        when(repository.save(any())).thenAnswer(inv -> inv.getArgument(0));

        var saved = service.bookmark(7L, "  XENON ", " /ˈzenɒn/ ", " ksenon gazi ");

        assertThat(saved.word()).isEqualTo("xenon");
        assertThat(saved.ipa()).isEqualTo("/ˈzenɒn/");
        assertThat(saved.meaning()).isEqualTo("ksenon gazi");

        assertThatThrownBy(() -> service.bookmark(7L, "a", "", "")).isInstanceOf(ApiException.class);
        assertThatThrownBy(() -> service.bookmark(7L, "x-ray!", "", "")).isInstanceOf(ApiException.class);
    }

    @Test
    void updatesNotesWhenBookmarkAlreadyExistsAndRespectsCapacityLimit() {
        FavoriteWord existing = new FavoriteWord(7L, "quartz", "", "eski ma'no", Instant.now());
        when(repository.findById(new FavoriteWord.Key(7L, "quartz"))).thenReturn(Optional.of(existing));
        when(repository.save(any())).thenAnswer(inv -> inv.getArgument(0));

        var updated = service.bookmark(7L, "QUARTZ", "/kwɔːts/", "kvars toshi");
        assertThat(updated.ipa()).isEqualTo("/kwɔːts/");
        assertThat(updated.meaning()).isEqualTo("kvars toshi");

        when(repository.findById(new FavoriteWord.Key(7L, "harbour"))).thenReturn(Optional.empty());
        when(repository.countByUserId(7L)).thenReturn((long) FavoriteWordService.MAX_FAVORITES);

        assertThatThrownBy(() -> service.bookmark(7L, "harbour", "", ""))
                .isInstanceOf(ApiException.class);
    }

    @Test
    void listsSortedBookmarksAndRemovesNormalizedWord() {
        when(repository.findByUserIdOrderBySavedAtDesc(7L))
                .thenReturn(List.of(new FavoriteWord(7L, "harbour", "/ˈhɑːbə/", "bandargoh", Instant.now())));

        var items = service.list(7L);
        assertThat(items).hasSize(1);
        assertThat(items.get(0).word()).isEqualTo("harbour");

        service.remove(7L, "  HARBOUR ");
        verify(repository).deleteByUserIdAndWord(7L, "harbour");
    }
}
