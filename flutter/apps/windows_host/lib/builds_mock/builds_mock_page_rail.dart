part of 'builds_mock_page.dart';

extension _BuildsMockRail on _BuildsMockPageState {
  Widget _buildRail(BuildContext context) {
    return NewUiBuildsRail(
      controller: _controller,
      searchController: _search,
    );
  }
}
