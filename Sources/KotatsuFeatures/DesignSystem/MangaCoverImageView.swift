import SwiftUI
import UIKit
import KotatsuNetwork

public struct MangaCoverImageView: View {
	private let urlString: String?
	private let sourceName: String?
	private let imageLoader: any ImageLoading
	private let aspectRatio: CGFloat

	@State private var loadedImage: UIImage?
	@State private var didFail: Bool = false

	public init(
		urlString: String?,
		sourceName: String?,
		imageLoader: any ImageLoading,
		aspectRatio: CGFloat = 2.0 / 3.0
	) {
		self.urlString = urlString
		self.sourceName = sourceName
		self.imageLoader = imageLoader
		self.aspectRatio = aspectRatio
	}

	public var body: some View {
		Color.clear
			.aspectRatio(aspectRatio, contentMode: .fit)
			.overlay {
				if let loadedImage {
					Image(uiImage: loadedImage)
						.resizable()
						.scaledToFill()
				} else if didFail {
					ZStack {
						AppTheme.surfaceElevated
						Image(systemName: "photo")
							.font(.system(size: 18, weight: .light))
							.foregroundStyle(AppTheme.textTertiary)
					}
				} else {
					MangaPlaceholder(aspectRatio: aspectRatio)
				}
			}
			.clipped()
			.clipShape(RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusSmall))
			.overlay(
				RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusSmall)
					.stroke(AppTheme.separator, lineWidth: 0.5)
			)
			.task(id: urlString) {
				await load()
			}
	}

	@MainActor
	private func load() async {
		loadedImage = nil
		didFail = false
		guard let urlString, !urlString.isEmpty, let url = URL(string: urlString) else {
			return
		}
		do {
			let image = try await imageLoader.loadImage(from: url, sourceName: sourceName)
			if !Task.isCancelled {
				loadedImage = image
			}
		} catch {
			if !Task.isCancelled {
				didFail = true
			}
		}
	}
}
