import 'package:sophie/models/base_entity.dart';

class ListUtils {
  static bool syncLists<T extends BaseEntity>(
    List<T> localList,
    List<T> backendList, {
    Function(T item)? onAdd,
    Function(T localItem, T backendItem)? onUpdate,
    Function(T item)? onRemove,
  }) {
    bool hasChanges = false;

    final localIndexById = {
      for (var i = 0; i < localList.length; i++) localList[i].id: i,
    };

    for (final backendItem in backendList) {
      final localIndex = localIndexById[backendItem.id];
      if (localIndex == null) {
        localList.add(backendItem);
        onAdd?.call(backendItem);
        hasChanges = true;
      } else {
        final localItem = localList[localIndex];
        if (!localItem.updatedAt.isAtSameMomentAs(backendItem.updatedAt)) {
          localList[localIndex] = backendItem;
          onUpdate?.call(localItem, backendItem);
          hasChanges = true;
        }
      }
    }

    final backendById = {for (final item in backendList) item.id: item};
    final toRemoveIds = <String>{};

    for (final localItem in localList) {
      final backendItem = backendById[localItem.id];
      if (backendItem == null) {
        toRemoveIds.add(localItem.id);
        onRemove?.call(localItem);
        hasChanges = true;
      }
    }

    localList.removeWhere((item) => toRemoveIds.contains(item.id));
    return hasChanges;
  }
}
