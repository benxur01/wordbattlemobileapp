package uz.wordbattle.user;

import java.util.List;
import org.springframework.data.jpa.repository.JpaRepository;

public interface FavoriteWordRepository extends JpaRepository<FavoriteWord, FavoriteWord.Key> {

    List<FavoriteWord> findByUserIdOrderBySavedAtDesc(Long userId);

    long countByUserId(Long userId);

    void deleteByUserId(Long userId);

    void deleteByUserIdAndWord(Long userId, String word);
}
