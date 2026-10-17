/// UI pagination state. Server totals describe the filtered collection.
class AdminListQuery {
  int page = 1;
  final int limit = 25;
  int total = 0;
  String search = '';
  String filter = '';

  int get lastPage => total == 0 ? 1 : (total / limit).ceil();
  bool get hasPrevious => page > 1;
  bool get hasNext => page < lastPage;

  void reset({String? search, String? filter}) {
    if (search != null) this.search = search.trim();
    if (filter != null) this.filter = filter;
    page = 1;
    total = 0;
  }

  /// A deletion can remove the current last page; reload the new last page.
  bool acceptTotal(int value) {
    total = value;
    if (page <= lastPage) return true;
    page = lastPage;
    return false;
  }
}
